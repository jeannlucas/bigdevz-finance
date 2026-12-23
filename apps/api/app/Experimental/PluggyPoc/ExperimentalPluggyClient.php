<?php

namespace App\Experimental\PluggyPoc;

use Closure;
use DateTimeImmutable;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Support\Str;
use JsonException;
use stdClass;
use Throwable;

/**
 * Cliente HTTP experimental para a POC Meu Pluggy BYOC.
 * Não persiste credenciais, bloqueia execução fora de testes unitários e preserva precisão decimal no JSON bruto.
 */
final class ExperimentalPluggyClient
{
    private readonly MockOnlyPluggyTransport $transport;

    private readonly Closure $sleeper;

    private readonly Closure $clock;

    private readonly Closure $monotonicClock;

    private readonly Closure $jitterProvider;

    private int $requestsUsed = 0;

    public function __construct(
        private readonly string $baseUrl = 'https://api.pluggy.ai',
        private readonly int $maxRetries = 2,
        private readonly int $baseDelayMs = 100,
        private readonly int $maxDelayMs = 2000,
        private readonly int $maxBudgetMs = 5000,
        private readonly int $maxRequests = 20,
        ?ExperimentalPluggyTransportInterface $transport = null,
        ?callable $sleeper = null,
        ?callable $clock = null,
        ?callable $jitterProvider = null,
    ) {
        if ($transport !== null && ! $transport instanceof MockOnlyPluggyTransport) {
            throw new \RuntimeException('ExperimentalPluggyClient requires MockOnlyPluggyTransport; arbitrary transports are forbidden.');
        }

        $this->transport = $transport ?? new MockOnlyPluggyTransport;
        $this->sleeper = $sleeper ? Closure::fromCallable($sleeper) : static function (int $ms): void {
            usleep($ms * 1000);
        };
        $this->clock = $clock ? Closure::fromCallable($clock) : static fn (): int => (int) floor(microtime(true) * 1000);
        $this->monotonicClock = $clock ? Closure::fromCallable($clock) : static fn (): int => intdiv(hrtime(true), 1_000_000);
        $this->jitterProvider = $jitterProvider ? Closure::fromCallable($jitterProvider) : static fn (int $maxMs): int => $maxMs > 0 ? random_int(0, $maxMs) : 0;
    }

    public function authenticate(string $clientId, string $clientSecret): array
    {
        if (trim($clientId) === '' || trim($clientSecret) === '') {
            return $this->sanitizedError('PLG_VALIDATION_ERROR', 'validation_error', 'Credenciais sintéticas ausentes.', false, 400);
        }

        $result = $this->requestWithRetry('post', "{$this->baseUrl}/auth", [
            'clientId' => $clientId,
            'clientSecret' => $clientSecret,
        ]);

        if (! $result['ok']) {
            return $result;
        }

        $apiKey = $result['body']['apiKey'] ?? null;
        if (! is_string($apiKey) || $apiKey === '') {
            return $this->sanitizedError('PLG_CONTRACT_ERROR', 'contract_error', 'Resposta de autenticação inválida.', false, $result['status']);
        }

        return [
            'ok' => true,
            'api_key' => $apiKey,
            'expires_in_seconds' => 7200,
        ];
    }

    public function getItem(string $apiKey, string $itemId): array
    {
        return $this->requestWithRetry('get', "{$this->baseUrl}/items/{$itemId}", [], [
            'X-API-KEY' => $apiKey,
        ]);
    }

    public function getAccounts(string $apiKey, string $itemId): array
    {
        return $this->requestWithRetry('get', "{$this->baseUrl}/accounts", ['itemId' => $itemId], [
            'X-API-KEY' => $apiKey,
        ]);
    }

    /**
     * @param  null|callable(): int  $consentGenerationProvider
     * @param  list<array>  $priorTransactions  Observações retornadas pela consulta simulada anterior da mesma conta.
     */
    public function listTransactions(
        string $apiKey,
        string $accountId,
        int $maxPages = 10,
        ?string $resumeNext = null,
        ?callable $consentGenerationProvider = null,
        array $priorTransactions = [],
    ): array {
        $startMs = ($this->monotonicClock)();
        $all = $resumeNext === null ? [] : $priorTransactions;
        $moneyParser = new ExperimentalPluggyMoneyParser;
        $seenObservations = [];
        foreach ($all as $index => $tx) {
            $key = $this->observationKey($tx, $accountId);
            if ($key !== null) {
                $attributes = $this->observationAttributes($tx, $moneyParser);
                $seenObservations[$key][$this->observationFingerprint($attributes)] = $index;
            }
        }
        $duplicatesSkipped = 0;
        $updatedCount = 0;
        $conflictsCount = 0;
        $seenCursors = [];
        $pages = 0;
        $next = $resumeNext ?? "?accountId={$accountId}";
        $initialGeneration = $consentGenerationProvider ? $consentGenerationProvider() : null;

        if ($resumeNext !== null && ! $this->isValidCursorString($resumeNext)) {
            return [
                'ok' => false,
                'error_code' => 'PLG_INVALID_CURSOR',
                'category' => 'invalid_cursor',
                'safe_message' => 'Cursor de retomada inválido.',
                'retryable' => false,
                'pages_fetched' => 0,
                'transactions' => [],
                'duplicates_skipped' => 0,
            ];
        }

        $incomplete = static function (array $error) use (&$next, &$pages, &$all, &$duplicatesSkipped, &$updatedCount, &$conflictsCount): array {
            return array_merge($error, [
                'resume_next' => $next,
                'pages_fetched' => $pages,
                'transactions' => $all,
                'duplicates_skipped' => $duplicatesSkipped,
                'updated_count' => $updatedCount,
                'conflicts_count' => $conflictsCount,
            ]);
        };

        while ($next !== null && $pages < $maxPages) {
            $seenCursors[$this->cursorKey($next)] = true;

            $url = str_starts_with($next, '?')
                ? "{$this->baseUrl}/v2/transactions{$next}"
                : "{$this->baseUrl}/v2/transactions?{$next}";

            $result = $this->requestWithRetry('get', $url, [], [
                'X-API-KEY' => $apiKey,
            ], startMs: $startMs, typedPage: true);

            if ($consentGenerationProvider !== null && $consentGenerationProvider() !== $initialGeneration) {
                return [
                    'ok' => false,
                    'error_code' => 'PLG_CONSENT_REVOKED',
                    'category' => 'consent_revoked_during_sync',
                    'safe_message' => 'Consentimento revogado durante a consulta; resultado descartado.',
                    'retryable' => false,
                    'pages_fetched' => $pages,
                    'transactions' => [],
                    'discarded_count' => count($all),
                ];
            }

            if (! $result['ok']) {
                return $incomplete($result);
            }

            $body = $result['body'];
            $results = $body->results ?? null;
            if (! is_array($results)) {
                return $incomplete($this->sanitizedError(
                    'PLG_CONTRACT_ERROR', 'contract_error', 'Formato inesperado na listagem de transações.', false, $result['status'],
                ));
            }

            $rawNext = $body->next ?? null;
            if ($rawNext !== null && ! $this->isValidCursorString($rawNext)) {
                return $incomplete($this->sanitizedError(
                    'PLG_INVALID_CURSOR', 'invalid_cursor', 'Cursor de paginação inválido recebido do provedor.', false, $result['status'],
                ));
            }

            if ($rawNext !== null && isset($seenCursors[$this->cursorKey($rawNext)])) {
                return $incomplete($this->sanitizedError(
                    'PLG_CURSOR_LOOP', 'cursor_loop_detected', 'Cursor de paginação repetido.', false, $result['status'],
                ));
            }

            $pageRows = [];
            foreach ($results as $tx) {
                if (! $tx instanceof stdClass) {
                    return $incomplete($this->sanitizedError(
                        'PLG_CONTRACT_ERROR', 'contract_error', 'Item de transação com formato inválido.', false, $result['status'],
                    ));
                }
                $pageRows[] = ExperimentalPluggyJsonDecoder::toLegacyValue($tx);
            }

            $pageTransactions = $all;
            $pageObservations = $seenObservations;
            $pageDuplicates = $pageUpdates = $pageConflicts = 0;
            foreach ($pageRows as $tx) {
                $key = $this->observationKey($tx, $accountId);
                if ($key === null) {
                    $pageTransactions[] = $tx;

                    continue;
                }

                $attributes = $this->observationAttributes($tx, $moneyParser);
                $fingerprint = $this->observationFingerprint($attributes);
                $previous = $pageObservations[$key] ?? [];
                if (isset($previous[$fingerprint])) {
                    $pageDuplicates++;

                    continue;
                }

                if ($previous !== []) {
                    $priorIndex = reset($previous);
                    $prior = $pageTransactions[$priorIndex];
                    $priorAttributes = $this->observationAttributes($prior, $moneyParser);
                    $compatible = $priorAttributes;
                    $compatible['status'] = 'POSTED';

                    if (count($previous) === 1
                        && ($prior['_experimental_conflict_review'] ?? false) !== true
                        && ($tx['_experimental_conflict_review'] ?? false) !== true
                        && $priorAttributes['status'] === 'PENDING'
                        && $compatible === $attributes) {
                        $pageTransactions[$priorIndex] = $tx;
                        $pageObservations[$key] = [$fingerprint => $priorIndex];
                        $pageUpdates++;

                        continue;
                    }

                    $reason = $this->observationConflictReason($priorAttributes, $attributes, count($previous) > 1);
                    foreach ($previous as $index) {
                        $pageTransactions[$index]['_experimental_conflict_review'] = true;
                        $pageTransactions[$index]['_experimental_conflict_reason'] ??= $reason;
                    }
                    $tx['_experimental_conflict_review'] = true;
                    $tx['_experimental_conflict_reason'] = $reason;
                    $pageConflicts++;
                }

                $pageObservations[$key][$fingerprint] = count($pageTransactions);
                $pageTransactions[] = $tx;
            }

            if ($this->budgetExhausted($startMs)) {
                return $incomplete($this->budgetError($result['attempts'], $result['status']));
            }

            $all = $pageTransactions;
            $seenObservations = $pageObservations;
            $duplicatesSkipped += $pageDuplicates;
            $updatedCount += $pageUpdates;
            $conflictsCount += $pageConflicts;
            $pages++;

            $next = $rawNext;
        }

        return [
            'ok' => true,
            'pages_fetched' => $pages,
            'truncated_by_page_limit' => $next !== null,
            'resume_next' => $next,
            'transactions' => $all,
            'duplicates_skipped' => $duplicatesSkipped,
            'updated_count' => $updatedCount,
            'conflicts_count' => $conflictsCount,
        ];
    }

    private function requestWithRetry(
        string $method,
        string $url,
        array $data = [],
        array $headers = [],
        ?int $startMs = null,
        bool $typedPage = false,
    ): array {
        $attempt = 0;
        $startMs ??= ($this->monotonicClock)();

        while (true) {
            if ($this->budgetExhausted($startMs)) {
                return $this->budgetError($attempt);
            }

            if ($this->requestsUsed >= $this->maxRequests) {
                return $this->sanitizedError('PLG_REQUEST_BUDGET_EXCEEDED', 'request_budget_exceeded', 'Orçamento de requisições esgotado.', false);
            }

            $this->requestsUsed++;

            try {
                $response = $this->transport->send($method, $url, $data, $headers);
                $status = $response->status();

                if ($this->budgetExhausted($startMs)) {
                    return $this->budgetError($attempt + 1, $status);
                }

                if ($response->successful()) {
                    try {
                        $decoded = $typedPage
                            ? ExperimentalPluggyJsonDecoder::decodeTyped($response->body())
                            : ExperimentalPluggyJsonDecoder::decodePreservingNumbers($response->body());
                    } catch (JsonException) {
                        return $this->sanitizedError('PLG_INVALID_JSON', 'contract_error', 'Corpo JSON inválido recebido.', false, $status);
                    }

                    if ($typedPage ? ! $decoded instanceof stdClass : ! is_array($decoded)) {
                        return $this->sanitizedError('PLG_CONTRACT_ERROR', 'contract_error', 'Estrutura JSON raiz inválida.', false, $status);
                    }

                    if ($this->budgetExhausted($startMs)) {
                        return $this->budgetError($attempt + 1, $status);
                    }

                    $success = ['ok' => true, 'status' => $status, 'body' => $decoded];

                    return $typedPage ? $success + ['attempts' => $attempt + 1] : $success;
                }

                $category = $this->classifyHttpError($status);
                $isTransient = in_array($category, ['rate_limited', 'transient_error'], true);
                $retryAfterHeader = $response->header('Retry-After');
                $retryAfterMs = $this->parseRetryAfterMs($retryAfterHeader);
                $retryAfterSeconds = $retryAfterMs !== null ? (int) ceil($retryAfterMs / 1000) : null;

                if ($isTransient && $attempt < $this->maxRetries) {
                    $delayMs = $retryAfterMs ?? $this->computeBackoffWithJitterMs($attempt);
                    if ($this->budgetExhausted($startMs, $delayMs)) {
                        return array_merge(
                            $this->sanitizedError('PLG_RETRY_BUDGET_EXCEEDED', 'retry_budget_exceeded', 'Tempo de espera excede o orçamento permitido.', true, $status),
                            ['retry_after_seconds' => $retryAfterSeconds ?? (int) ceil($delayMs / 1000), 'attempts' => $attempt + 1]
                        );
                    }

                    if ($delayMs > 0) {
                        ($this->sleeper)($delayMs);
                    }

                    $attempt++;

                    continue;
                }

                return array_merge(
                    $this->sanitizedError('PLG_HTTP_'.strtoupper($category), $category, 'Falha na comunicação com o provedor simulado.', $isTransient, $status),
                    ['retry_after_seconds' => $retryAfterSeconds, 'attempts' => $attempt + 1]
                );
            } catch (ConnectionException) {
                if ($this->budgetExhausted($startMs)) {
                    return $this->budgetError($attempt + 1);
                }
                if ($attempt < $this->maxRetries) {
                    $delayMs = $this->computeBackoffWithJitterMs($attempt);
                    if ($this->budgetExhausted($startMs, $delayMs)) {
                        return $this->sanitizedError('PLG_RETRY_BUDGET_EXCEEDED', 'retry_budget_exceeded', 'Orçamento temporal esgotado durante reconexão.', true);
                    }
                    if ($delayMs > 0) {
                        ($this->sleeper)($delayMs);
                    }
                    $attempt++;

                    continue;
                }

                return array_merge(
                    $this->sanitizedError('PLG_CONNECTION_ERROR', 'connection_error', 'Falha de rede ao contatar o provedor simulado.', true),
                    ['attempts' => $attempt + 1]
                );
            } catch (Throwable) {
                if ($this->budgetExhausted($startMs)) {
                    return $this->budgetError($attempt + 1);
                }

                return array_merge(
                    $this->sanitizedError('PLG_INTERNAL_ERROR', 'internal_error', 'Erro interno inesperado no cliente simulado.', false),
                    ['attempts' => $attempt + 1]
                );
            }
        }
    }

    private function budgetExhausted(int $startMs, int $waitMs = 0): bool
    {
        return max(0, ($this->monotonicClock)() - $startMs) + $waitMs >= $this->maxBudgetMs;
    }

    private function budgetError(int $attempts, ?int $status = null): array
    {
        return $this->sanitizedError(
            'PLG_RETRY_BUDGET_EXCEEDED', 'retry_budget_exceeded', 'Orçamento temporal total esgotado.', true, $status,
        ) + ['attempts' => $attempts];
    }

    private function computeBackoffWithJitterMs(int $attempt): int
    {
        $expDelay = min($this->maxDelayMs, $this->baseDelayMs * (2 ** $attempt));
        $jitter = (int) ($this->jitterProvider)((int) floor($expDelay / 2));

        return min($this->maxDelayMs, $expDelay + max(0, $jitter));
    }

    private function parseRetryAfterMs(?string $header): ?int
    {
        if ($header === null || strlen($header) > 128 || preg_match('/[\x00-\x1F\x7F]/', $header) === 1) {
            return null;
        }

        $trimmed = trim($header);
        if ($trimmed === '') {
            return null;
        }

        if (ctype_digit($trimmed)) {
            $seconds = (int) $trimmed;
            if ($seconds < 0 || $seconds > 86400) {
                return null;
            }

            return $seconds * 1000;
        }

        $formats = [
            'D, d M Y H:i:s \G\M\T',
            DateTimeImmutable::RFC1123,
            DateTimeImmutable::RFC850,
        ];

        foreach ($formats as $format) {
            $target = DateTimeImmutable::createFromFormat($format, $trimmed);
            if ($target !== false) {
                $nowMs = (int) ($this->clock)();
                $diffMs = ($target->getTimestamp() * 1000) - $nowMs;

                return max(0, min($diffMs, 86400 * 1000));
            }
        }

        return null;
    }

    private function isValidCursorString(mixed $cursor): bool
    {
        if (! is_string($cursor)) {
            return false;
        }

        if (trim($cursor) === '' || strlen($cursor) > 2048) {
            return false;
        }

        return preg_match('/[\x00-\x1F\x7F]/', $cursor) !== 1;
    }

    private function cursorKey(string $cursor): string
    {
        return str_starts_with($cursor, '?') ? substr($cursor, 1) : $cursor;
    }

    private function observationConflictReason(array $prior, array $current, bool $multipleVersions): string
    {
        foreach (['amount', 'type', 'currencyCode'] as $field) {
            if ($prior[$field] !== $current[$field]) {
                return 'financial_conflict';
            }
        }

        if ($multipleVersions) {
            return 'ambiguous_order';
        }
        if ($prior['status'] === 'POSTED' && $current['status'] === 'PENDING') {
            return 'state_regression';
        }

        $prior['status'] = $current['status'];

        return $prior === $current ? 'ambiguous_order' : 'attributes_changed';
    }

    private function observationKey(array $tx, string $accountId): ?string
    {
        $id = $tx['id'] ?? null;
        $account = $tx['accountId'] ?? $accountId;

        return is_string($id) && $id !== '' && is_string($account)
            ? serialize([$account, $id])
            : null;
    }

    private function observationAttributes(array $tx, ExperimentalPluggyMoneyParser $moneyParser): array
    {
        $currency = $this->upperCaseField($tx['currencyCode'] ?? null);
        $amount = $tx['amount'] ?? null;
        $type = $tx['type'] ?? null;
        $parsed = $moneyParser->parseToCents($amount, is_string($currency) ? $currency : '');
        $attributes = [
            'status' => $this->upperCaseField($tx['status'] ?? null),
            'amount' => $parsed['cents'] ?? $amount,
            'type' => is_string($type) ? strtoupper($type) : $type,
            'currencyCode' => $currency,
        ];

        foreach (['accountId', 'date', 'description', 'providerId', 'category', 'operationType', 'paymentData', '_internal_same_ownership_hint'] as $field) {
            $attributes[$field] = $tx[$field] ?? null;
        }

        return $attributes;
    }

    private function observationFingerprint(array $attributes): string
    {
        return hash('sha256', serialize($attributes));
    }

    private function upperCaseField(mixed $value): mixed
    {
        return is_string($value) ? strtoupper(trim($value)) : $value;
    }

    private function classifyHttpError(int $status): string
    {
        return match (true) {
            $status === 401 => 'auth_error',
            $status === 403 => 'consent_or_forbidden',
            $status === 400 || $status === 404 || $status === 410 => 'permanent_error',
            $status === 429 => 'rate_limited',
            $status === 408 || $status >= 500 => 'transient_error',
            default => 'permanent_error',
        };
    }

    private function sanitizedError(
        string $errorCode,
        string $category,
        string $safeMessage,
        bool $retryable,
        ?int $status = null,
    ): array {
        return [
            'ok' => false,
            'error_code' => $errorCode,
            'category' => $category,
            'safe_message' => $safeMessage,
            'retryable' => $retryable,
            'status' => $status,
            'correlation_id' => (string) Str::uuid(),
        ];
    }
}
