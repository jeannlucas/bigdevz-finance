<?php

declare(strict_types=1);

namespace BigDevZ\Homologation\Pluggy;

use App\Experimental\PluggyPoc\ExperimentalPluggyJsonDecoder;
use App\Experimental\PluggyPoc\ExperimentalPluggyJsonNumber;
use App\Experimental\PluggyPoc\ExperimentalPluggyMoneyParser;
use DateTimeImmutable;
use RuntimeException;
use stdClass;

require_once __DIR__.'/HomologationBudgetAndPolicy.php';
require_once __DIR__.'/HomologationResponseValidator.php';
require_once __DIR__.'/HomologationTransportInterface.php';
require_once __DIR__.'/GuardedCurlHomologationTransport.php';

if (PHP_SAPI !== 'cli' || ! function_exists('posix_isatty') || ! posix_isatty(STDIN)) {
    fwrite(STDERR, "TTY_REQUIRED\n");
    exit(1);
}

$readLine = static function (string $prompt): string {
    fwrite(STDERR, $prompt);
    $line = fgets(STDIN);
    fwrite(STDERR, "\n");
    if ($line === false) {
        throw new RuntimeException('INPUT_ABORTED');
    }

    return trim($line);
};

$networkBudgetMs = 30000;
$networkElapsedMs = 0;
$requestsMade = 0;
$maxRequests = HomologationBudgetAndPolicy::MAX_TOTAL_REQUESTS; // 10
$maxPagesPerAccount = HomologationBudgetAndPolicy::MAX_TRANSACTION_PAGES; // 2

$httpCall = static function (string $method, string $url, array $headers, ?string $body) use (&$networkElapsedMs, &$requestsMade, $networkBudgetMs, $maxRequests): array {
    if ($requestsMade >= $maxRequests) {
        throw new RuntimeException('BUDGET_REQUESTS_EXHAUSTED');
    }
    $remainingMs = $networkBudgetMs - $networkElapsedMs;
    if ($remainingMs <= 0) {
        throw new RuntimeException('BUDGET_TIME_EXHAUSTED');
    }

    GuardedCurlHomologationTransport::assertAllowedUrl($url, $method);

    $ch = curl_init($url);
    if ($ch === false) {
        throw new RuntimeException('CURL_INIT_FAILED');
    }

    $responseBody = '';
    $responseHeaders = [];
    $abortedSize = false;
    $timeoutMs = max(1, min(5000, $remainingMs));

    curl_setopt_array($ch, [
        CURLOPT_CUSTOMREQUEST => $method,
        CURLOPT_HTTPHEADER => $headers,
        CURLOPT_RETURNTRANSFER => false,
        CURLOPT_FOLLOWLOCATION => false,
        CURLOPT_MAXREDIRS => 0,
        CURLOPT_SSL_VERIFYPEER => true,
        CURLOPT_SSL_VERIFYHOST => 2,
        CURLOPT_TIMEOUT_MS => $timeoutMs,
        CURLOPT_CONNECTTIMEOUT_MS => $timeoutMs,
        CURLOPT_HEADERFUNCTION => static function ($ch, string $headerLine) use (&$responseHeaders): int {
            $len = strlen($headerLine);
            $parts = explode(':', $headerLine, 2);
            if (count($parts) === 2) {
                $responseHeaders[strtolower(trim($parts[0]))] = trim($parts[1]);
            }

            return $len;
        },
        CURLOPT_WRITEFUNCTION => static function ($ch, string $chunk) use (&$responseBody, &$abortedSize): int {
            if (strlen($responseBody) + strlen($chunk) > HomologationBudgetAndPolicy::MAX_RESPONSE_BYTES) {
                $abortedSize = true;

                return 0;
            }
            $responseBody .= $chunk;

            return strlen($chunk);
        },
    ]);

    if ($body !== null) {
        curl_setopt($ch, CURLOPT_POSTFIELDS, $body);
    }

    $requestsMade++;
    $startNs = hrtime(true);
    $ok = curl_exec($ch);
    $elapsedMs = (int) ceil((hrtime(true) - $startNs) / 1_000_000);
    $networkElapsedMs += max(1, $elapsedMs);

    $status = (int) curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    $redirectUrl = curl_getinfo($ch, CURLINFO_REDIRECT_URL);
    $errno = curl_errno($ch);
    curl_close($ch);

    if ($abortedSize) {
        throw new RuntimeException('RESPONSE_TOO_LARGE');
    }
    if (is_string($redirectUrl) && $redirectUrl !== '') {
        throw new RuntimeException('REDIRECT_BLOCKED');
    }
    if ($ok === false || $errno !== 0) {
        if ($errno === CURLE_OPERATION_TIMEDOUT && $networkElapsedMs >= $networkBudgetMs) {
            throw new RuntimeException('BUDGET_TIME_EXHAUSTED');
        }
        throw new RuntimeException('TRANSPORT_ERROR_'.$errno);
    }
    if ($networkElapsedMs >= $networkBudgetMs) {
        throw new RuntimeException('BUDGET_TIME_EXHAUSTED');
    }

    return ['status' => $status, 'headers' => $responseHeaders, 'body' => $responseBody];
};

try {
    fwrite(STDERR, "=== HOMOLOGACAO REAL INDIVIDUAL MEU PLUGGY BYOC (CP-01.HOM.1) ===\n");
    fwrite(STDERR, "Limites: 1 Item, ate 2 contas, max 10 reqs, max 2 paginas/conta, 30000 ms rede, 1 MiB/resp, 0 retries.\n");
    fwrite(STDERR, "Nenhum segredo ou dado bancario sera persistido ou exibido.\n");

    $confirm = $readLine('Digite AUTORIZAR_SESSAO_REAL para prosseguir: ');
    if ($confirm !== 'AUTORIZAR_SESSAO_REAL') {
        fwrite(STDERR, "SESSION_CANCELLED\n");
        exit(2);
    }

    $clientId = $readLine('Client ID: ');
    $clientSecret = $readLine('Client Secret: ');
    $itemId = $readLine('Item ID (UUID): ');

    if ($clientId === '' || $clientSecret === ''
        || preg_match('/\A'.HomologationResponseValidator::UUID.'\z/', $itemId) !== 1) {
        fwrite(STDERR, "INVALID_INPUT_FORMAT\n");
        exit(2);
    }

    // 1. POST /auth
    $authRes = $httpCall('POST', 'https://api.pluggy.ai/auth', ['Content-Type: application/json', 'Accept: application/json'], json_encode(['clientId' => $clientId, 'clientSecret' => $clientSecret], JSON_THROW_ON_ERROR));
    $clientId = '';
    $clientSecret = '';
    unset($clientId, $clientSecret);

    if ($authRes['status'] === 429 || $authRes['status'] === 503) {
        throw new RuntimeException('RATE_LIMITED_AUTH_'.$authRes['status']);
    }
    if ($authRes['status'] < 200 || $authRes['status'] >= 300) {
        throw new RuntimeException('AUTH_FAILED_HTTP_'.$authRes['status']);
    }
    $authJson = ExperimentalPluggyJsonDecoder::decodeTyped($authRes['body']);
    $apiKey = is_object($authJson) && is_string($authJson->apiKey ?? null) ? $authJson->apiKey : '';
    if ($apiKey === '') {
        throw new RuntimeException('AUTH_MISSING_API_KEY');
    }
    $authHeaders = ['X-API-KEY: '.$apiKey, 'Accept: application/json'];
    $apiKey = '';
    unset($apiKey);

    // 2. GET /items/{itemId}
    $itemRes = $httpCall('GET', 'https://api.pluggy.ai/items/'.$itemId, $authHeaders, null);
    if ($itemRes['status'] === 429 || $itemRes['status'] === 503) {
        throw new RuntimeException('RATE_LIMITED_ITEM_'.$itemRes['status']);
    }
    if ($itemRes['status'] < 200 || $itemRes['status'] >= 300) {
        throw new RuntimeException('ITEM_FAILED_HTTP_'.$itemRes['status']);
    }
    $itemJson = ExperimentalPluggyJsonDecoder::decodeTyped($itemRes['body']);
    $itemStatus = is_object($itemJson) && is_string($itemJson->status ?? null) ? $itemJson->status : 'UNKNOWN';
    $connectorId = is_object($itemJson) && is_object($itemJson->connector ?? null) ? ($itemJson->connector->id ?? null) : null;
    $consentExpiresAt = is_object($itemJson) ? ($itemJson->consentExpiresAt ?? null) : null;
    HomologationResponseValidator::item($itemJson, $itemId);

    // 3. GET /accounts?itemId={itemId}
    $accRes = $httpCall('GET', 'https://api.pluggy.ai/accounts?itemId='.$itemId, $authHeaders, null);
    if ($accRes['status'] === 429 || $accRes['status'] === 503) {
        throw new RuntimeException('RATE_LIMITED_ACCOUNTS_'.$accRes['status']);
    }
    if ($accRes['status'] < 200 || $accRes['status'] >= 300) {
        throw new RuntimeException('ACCOUNTS_FAILED_HTTP_'.$accRes['status']);
    }
    $accJson = ExperimentalPluggyJsonDecoder::decodeTyped($accRes['body']);
    $accountsList = is_object($accJson) && is_array($accJson->results ?? null) ? $accJson->results : [];
    $accountsCount = count($accountsList);
    if ($accountsCount === 0) {
        throw new RuntimeException('NO_ACCOUNTS_FOUND');
    }

    fwrite(STDERR, "Contas disponiveis no Item:\n");
    foreach ($accountsList as $idx => $acc) {
        $accIdStr = is_object($acc) && is_string($acc->id ?? null) ? $acc->id : '';
        $maskedId = strlen($accIdStr) >= 4 ? '****'.substr($accIdStr, -4) : '****';
        $accType = is_object($acc) && is_string($acc->type ?? null) ? $acc->type : 'UNKNOWN';
        $accSubtype = is_object($acc) && is_string($acc->subtype ?? null) ? $acc->subtype : 'UNKNOWN';
        $accCurrency = is_object($acc) && is_string($acc->currencyCode ?? null) ? $acc->currencyCode : 'UNKNOWN';
        fwrite(STDERR, sprintf("  [%d] %s / %s (%s) ID: %s\n", $idx + 1, $accType, $accSubtype, $accCurrency, $maskedId));
    }
    $maxChoice = $accountsCount === 2 ? 3 : $accountsCount;
    if ($accountsCount === 2) {
        fwrite(STDERR, "  [3] Ambas as contas\n");
    }

    $choiceRaw = $readLine('Selecione o numero da opcao (1-'.$maxChoice.'): ');
    if (preg_match('/\A[0-9]+\z/', $choiceRaw) !== 1) {
        throw new RuntimeException('INVALID_ACCOUNT_SELECTION');
    }
    $choiceNum = (int) $choiceRaw;
    if ($choiceNum < 1 || $choiceNum > $maxChoice) {
        throw new RuntimeException('INVALID_ACCOUNT_SELECTION');
    }

    $selectedIndices = ($accountsCount === 2 && $choiceNum === 3) ? [0, 1] : [$choiceNum - 1];
    $accountsResults = [];

    $moneyParser = new ExperimentalPluggyMoneyParser;
    $jsonTypeOf = static function (mixed $v): string {
        if ($v === null) {
            return 'null';
        }
        if ($v instanceof ExperimentalPluggyJsonNumber) {
            return 'number';
        }
        if (is_bool($v)) {
            return 'boolean';
        }
        if (is_string($v)) {
            return 'string';
        }
        if (is_array($v)) {
            return 'array';
        }
        if (is_object($v)) {
            return 'object';
        }

        return gettype($v);
    };
    $validDate = static function (mixed $v): bool {
        if (! is_string($v) || preg_match('/\A(?!0000)\d{4}-\d{2}-\d{2}T(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d(?:\.\d{1,6})?(?:Z|[+-](?:[01]\d|2[0-3]):[0-5]\d)\z/', $v) !== 1) {
            return false;
        }
        new DateTimeImmutable($v);

        return DateTimeImmutable::getLastErrors() === false;
    };
    $validMoney = static function (mixed $v) use ($moneyParser): bool {
        return $v instanceof ExperimentalPluggyJsonNumber && ($moneyParser->parseToCents($v->literal, 'BRL')['ok'] ?? false);
    };
    $inspectTransactions = static function (mixed $txJson, string $accountId, string $accType, string $accSubtype, int $pageNum) use ($jsonTypeOf, $validDate, $validMoney): array {
        if (! $txJson instanceof stdClass || ! is_array($txJson->results ?? null) || ! property_exists($txJson, 'next') || count($txJson->results) > 500) {
            throw new RuntimeException('INVALID_RESPONSE');
        }
        $counts = ['valid' => 0, 'pending' => 0, 'needs_review' => 0, 'invalid' => 0];
        $diagnostics = [];
        $addDiag = static function (int $idx, string $field, string $code, string $expected, mixed $received) use (&$diagnostics, $accType, $accSubtype, $pageNum, $jsonTypeOf): void {
            if (count($diagnostics) >= 5) {
                return;
            }
            $diagnostics[] = [
                'stage' => 'transactions',
                'account_type' => $accType,
                'account_subtype' => $accSubtype,
                'page' => $pageNum,
                'tx_index' => $idx,
                'rejected_field' => $field,
                'rejection_code' => $code,
                'expected_type' => $expected,
                'received_type' => $jsonTypeOf($received),
            ];
        };

        foreach ($txJson->results as $idx => $row) {
            if (! $row instanceof stdClass) {
                throw new RuntimeException('TRANSACTION_INVALID_FIELD_TYPE');
            }
            if (($row->accountId ?? null) !== $accountId) {
                throw new RuntimeException('TRANSACTION_ACCOUNT_MISMATCH');
            }
            if (! property_exists($row, 'id') || ! is_string($row->id) || $row->id === '') {
                $counts['invalid']++;
                $addDiag($idx, 'id', 'TRANSACTION_MISSING_REQUIRED_FIELD', 'string', $row->id ?? null);

                continue;
            }
            $currency = $row->currencyCode ?? null;
            if ($currency !== 'BRL') {
                $counts['needs_review']++;
                $addDiag($idx, 'currencyCode', 'TRANSACTION_UNSUPPORTED_CURRENCY', 'string(BRL)', $currency);

                continue;
            }
            $status = $row->status ?? null;
            if (! in_array($status, ['PENDING', 'POSTED'], true)) {
                $counts['needs_review']++;
                $addDiag($idx, 'status', 'TRANSACTION_UNSUPPORTED_STATUS', 'string(PENDING|POSTED)', $status);

                continue;
            }
            if (! $validDate($row->date ?? null)) {
                $counts['invalid']++;
                $addDiag($idx, 'date', 'TRANSACTION_INVALID_DATE', 'string(ISO8601)', $row->date ?? null);

                continue;
            }
            if (! $validMoney($row->amount ?? null)) {
                $counts['invalid']++;
                $addDiag($idx, 'amount', 'TRANSACTION_INVALID_AMOUNT', 'number(BRL)', $row->amount ?? null);

                continue;
            }
            if (isset($row->balance) && ! $validMoney($row->balance)) {
                $counts['needs_review']++;
                $addDiag($idx, 'balance', 'TRANSACTION_INVALID_AMOUNT', 'number(BRL)|null', $row->balance);

                continue;
            }
            if ($status === 'PENDING') {
                $counts['pending']++;
            } else {
                $counts['valid']++;
            }
        }

        return ['counts' => $counts, 'diagnostics' => $diagnostics];
    };

    // 4. GET /v2/transactions para cada conta selecionada (max 2 paginas/conta)
    foreach ($selectedIndices as $idx) {
        $accObj = $accountsList[$idx] ?? null;
        if (! is_object($accObj) || ! is_string($accObj->id ?? null)) {
            throw new RuntimeException('INVALID_ACCOUNT_SELECTION');
        }
        $accountId = $accObj->id;
        $accType = is_string($accObj->type ?? null) ? $accObj->type : 'UNKNOWN';
        $accSubtype = is_string($accObj->subtype ?? null) ? $accObj->subtype : 'UNKNOWN';

        HomologationResponseValidator::accounts($accJson, $itemId, $accountId);

        $pagesFetched = 0;
        $counts = ['valid' => 0, 'pending' => 0, 'needs_review' => 0, 'invalid' => 0];
        $diagnostics = [];
        $cursor = null;
        $hasNext = false;
        do {
            $txUrl = 'https://api.pluggy.ai/v2/transactions?accountId='.$accountId.($cursor !== null ? '&after='.rawurlencode($cursor) : '');
            $txRes = $httpCall('GET', $txUrl, $authHeaders, null);
            if ($txRes['status'] === 429 || $txRes['status'] === 503) {
                throw new RuntimeException('RATE_LIMITED_TX_'.$txRes['status']);
            }
            if ($txRes['status'] < 200 || $txRes['status'] >= 300) {
                throw new RuntimeException('TX_FAILED_HTTP_'.$txRes['status']);
            }
            $txJson = ExperimentalPluggyJsonDecoder::decodeTyped($txRes['body']);
            $inspected = $inspectTransactions($txJson, $accountId, $accType, $accSubtype, $pagesFetched + 1);
            foreach ($counts as $k => $v) {
                $counts[$k] += $inspected['counts'][$k];
            }
            foreach ($inspected['diagnostics'] as $d) {
                if (count($diagnostics) < 5) {
                    $diagnostics[] = $d;
                }
            }
            $cursor = HomologationResponseValidator::cursor($txJson->next ?? null, $accountId, $cursor);
            $pagesFetched++;
            $hasNext = $cursor !== null;
        } while ($cursor !== null && $pagesFetched < $maxPagesPerAccount);

        $accountsResults[] = [
            'type' => $accType,
            'subtype' => $accSubtype,
            'pages_fetched' => $pagesFetched,
            'valid_count' => $counts['valid'],
            'pending_count' => $counts['pending'],
            'needs_review_count' => $counts['needs_review'],
            'invalid_count' => $counts['invalid'],
            'pagination_has_next' => $hasNext,
            'diagnostics' => $diagnostics,
        ];
    }

    echo json_encode([
        'status' => 'HOMOLOGATION_SUCCESS',
        'requests_made' => $requestsMade,
        'network_elapsed_ms' => $networkElapsedMs,
        'network_budget_ms' => $networkBudgetMs,
        'auth_http' => $authRes['status'],
        'item_http' => $itemRes['status'],
        'item_status' => $itemStatus,
        'connector_id' => $connectorId,
        'consent_expires_present' => is_string($consentExpiresAt) && $consentExpiresAt !== '',
        'accounts_http' => $accRes['status'],
        'accounts_count' => $accountsCount,
        'selected_accounts_count' => count($accountsResults),
        'accounts_results' => $accountsResults,
    ], JSON_PRETTY_PRINT)."\n";
} catch (\Throwable $e) {
    $code = preg_match('/\A[A-Z0-9_]+\z/', $e->getMessage()) === 1 ? $e->getMessage() : 'INTERNAL_SAFE_ERROR';
    fwrite(STDERR, 'HOMOLOGATION_STOPPED: '.$code."\n");
    exit(1);
}
