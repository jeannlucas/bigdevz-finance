<?php

declare(strict_types=1);

namespace BigDevZ\Homologation\Pluggy;

use DateTimeImmutable;
use DateTimeZone;
use RuntimeException;
use SensitiveParameter;
use Throwable;

require_once __DIR__.'/HomologationResponseValidator.php';

final class HomologationRunner
{
    private const ORIGIN = 'https://api.pluggy.ai';

    private bool $started = false;

    public function __construct(
        private readonly HomologationTransportInterface $transport,
        #[SensitiveParameter] private readonly HomologationCredentialVault $vault,
        private readonly HomologationBudgetAndPolicy $policy,
    ) {}

    public function run(): array
    {
        if ($this->started) {
            throw new RuntimeException('SESSION_ALREADY_USED');
        }
        $this->started = true;
        try {
            return $this->simulate();
        } finally {
            $this->vault->wipe();
        }
    }

    private function simulate(): array
    {
        $itemId = $this->vault->itemId();
        $accountId = $this->vault->accountId();
        if (! HomologationResponseValidator::isIdentifier($accountId)) {
            throw new RuntimeException('ACCOUNT_SELECTION_REQUIRED');
        }
        if (! HomologationResponseValidator::isIdentifier($itemId)) {
            throw new RuntimeException('ITEM_SELECTION_REQUIRED');
        }

        $auth = HomologationResponseValidator::object($this->dispatch('POST', '/auth', [
            'Content-Type' => 'application/json',
        ], json_encode([
            'clientId' => $this->vault->clientId(),
            'clientSecret' => $this->vault->clientSecret(),
        ], JSON_THROW_ON_ERROR)));
        $key = $auth->apiKey ?? null;
        if (! is_string($key) || ! preg_match('/\A[!-~]{1,4096}\z/', $key)) {
            throw new RuntimeException('AUTH_INVALID_RESPONSE');
        }

        $headers = ['X-API-KEY' => $key];
        $item = $this->dispatch('GET', '/items/'.$itemId, $headers);
        HomologationResponseValidator::item(HomologationResponseValidator::object($item), $itemId);
        $accounts = $this->dispatch('GET', '/accounts?itemId='.$itemId, $headers);
        $accountsCount = HomologationResponseValidator::accounts(HomologationResponseValidator::object($accounts), $itemId, $accountId);

        $count = 0;
        $cursor = null;
        do {
            $this->policy->consumeTransactionPageSlot();
            $query = http_build_query(array_filter(['accountId' => $accountId, 'after' => $cursor], static fn ($value) => $value !== null), '', '&', PHP_QUERY_RFC3986);
            $page = HomologationResponseValidator::object($this->dispatch('GET', '/v2/transactions?'.$query, $headers));
            $pageCount = HomologationResponseValidator::transactionCount($page, $accountId);
            $cursor = HomologationResponseValidator::cursor($page->next, $accountId, $cursor);
            $this->policy->remainingMs();
            $count += $pageCount;
        } while ($cursor !== null && $this->policy->pagesFetched() < HomologationBudgetAndPolicy::MAX_TRANSACTION_PAGES);

        $this->policy->remainingMs();

        return [
            'status' => 'SIMULATED_OK',
            'requests_made' => $this->policy->requestsMade(),
            'pages_fetched' => $this->policy->pagesFetched(),
            'accounts_count' => $accountsCount,
            'transactions_count' => $count,
            'sample_limited' => $cursor !== null,
            'persisted_records' => 0,
        ];
    }

    private function dispatch(string $method, #[SensitiveParameter] string $path, #[SensitiveParameter] array $headers = [], #[SensitiveParameter] ?string $body = null): string
    {
        $timeoutMs = $this->policy->consumeRequestSlot();
        try {
            $response = $this->transport->send($method, self::ORIGIN.$path, $headers, $body, $timeoutMs);
        } catch (Throwable) {
            $this->policy->remainingMs();
            throw new RuntimeException('TRANSPORT_FAILURE');
        }
        $this->policy->remainingMs();

        if (! is_string($response['body'] ?? null) || ! is_int($response['status'] ?? null) || ! is_array($response['headers'] ?? null)) {
            throw new RuntimeException('INVALID_RESPONSE');
        }
        if (strlen($response['body']) > HomologationBudgetAndPolicy::MAX_RESPONSE_BYTES) {
            throw new RuntimeException('RESPONSE_TOO_LARGE');
        }
        $status = $response['status'];
        if ($status >= 300 && $status < 400) {
            throw new RuntimeException('REDIRECT_BLOCKED');
        }
        if ($status < 200 || $status >= 600) {
            throw new RuntimeException('INVALID_RESPONSE');
        }
        if ($status >= 400) {
            $wait = in_array($status, [429, 503], true) && self::serverRequestedWait($response['headers']);
            throw new RuntimeException('HTTP_ERROR_'.$status.($wait ? '_RETRY_AFTER_PRESENT' : ''));
        }

        return $response['body'];
    }

    private static function serverRequestedWait(#[SensitiveParameter] array $headers): bool
    {
        $value = array_change_key_case($headers, CASE_LOWER)['retry-after'] ?? null;
        if (! is_string($value) || strlen($value) > 64) {
            return false;
        }
        $value = trim($value);
        if (ctype_digit($value)) {
            return true;
        }
        $format = 'D, d M Y H:i:s \G\M\T';
        $date = DateTimeImmutable::createFromFormat($format, $value, new DateTimeZone('UTC'));

        return $date !== false && $date->format($format) === $value;
    }
}
