<?php

namespace App\Services\Pluggy;

use Illuminate\Support\Facades\Cache;
use RuntimeException;

class PluggyApiClient
{
    public function __construct(
        private readonly PluggyHttpTransportInterface $transport,
    ) {}

    public function authenticate(string $clientId, string $clientSecret, ?int $connectionId = null): string
    {
        $cacheKey = $connectionId !== null ? "pluggy:api_key:conn:{$connectionId}" : null;
        if ($cacheKey !== null) {
            $cached = Cache::get($cacheKey);
            if (is_string($cached) && $cached !== '') {
                return $cached;
            }
        }

        $response = $this->requestWithRetry('POST', $this->url('/auth'), [
            'Content-Type' => 'application/json',
        ], [], [
            'clientId' => $clientId,
            'clientSecret' => $clientSecret,
        ]);

        $data = $this->decodeJson($response['body']);
        $apiKey = (string) ($data['apiKey'] ?? '');
        if ($apiKey === '') {
            throw new RuntimeException('Resposta de autenticação Pluggy sem apiKey.');
        }

        if ($cacheKey !== null) {
            Cache::put($cacheKey, $apiKey, now()->addMinutes(110));
        }

        return $apiKey;
    }

    public function invalidateCachedToken(int $connectionId): void
    {
        Cache::forget("pluggy:api_key:conn:{$connectionId}");
    }

    /**
     * @return array<string, mixed>
     */
    public function getItem(string $apiKey, string $itemId): array
    {
        $response = $this->requestWithRetry('GET', $this->url("/items/{$itemId}"), [
            'X-API-KEY' => $apiKey,
        ]);

        return $this->decodeJson($response['body']);
    }

    /**
     * @return array<int, array<string, mixed>>
     */
    public function listAccounts(string $apiKey, string $itemId): array
    {
        $response = $this->requestWithRetry('GET', $this->url('/accounts'), [
            'X-API-KEY' => $apiKey,
        ], ['itemId' => $itemId]);

        $data = $this->decodeJson($response['body']);

        return is_array($data['results'] ?? null) ? $data['results'] : [];
    }

    /**
     * @return array{results: array<int, array<string, mixed>>, nextCursor: ?string}
     */
    public function listTransactionsPage(
        string $apiKey,
        string $accountId,
        ?string $from = null,
        ?string $cursor = null,
        ?int $pageSize = null,
    ): array {
        $query = [
            'accountId' => $accountId,
        ];
        if ($from !== null) {
            $query['dateFrom'] = $from;
        }

        $after = $this->extractCursor($cursor);
        if ($after !== null) {
            $query['after'] = $after;
        }

        $response = $this->requestWithRetry('GET', $this->url('/v2/transactions'), [
            'X-API-KEY' => $apiKey,
        ], $query);

        $data = $this->decodeJson($response['body']);
        $nextCursor = $data['next'] ?? $data['nextCursor'] ?? null;

        return [
            'results' => is_array($data['results'] ?? null) ? $data['results'] : [],
            'nextCursor' => $this->extractCursor($nextCursor),
        ];
    }

    /**
     * A Pluggy devolve `next` como query string pronta ("?accountId=...&after=...").
     * Só o valor de `after` pode ser reenviado como cursor.
     */
    private function extractCursor(mixed $next): ?string
    {
        if (! is_string($next) || $next === '') {
            return null;
        }

        if (! str_starts_with($next, '?')) {
            return $next;
        }

        parse_str(substr($next, 1), $parameters);
        $after = $parameters['after'] ?? null;
        if (! is_string($after) || $after === '') {
            throw new RuntimeException('Cursor de paginação inválido na resposta da API Pluggy.');
        }

        return $after;
    }

    /**
     * @param  array<string, string>  $headers
     * @param  array<string, mixed>  $query
     * @param  array<string, mixed>|null  $jsonBody
     * @return array{status: int, headers: array<string, string>, body: string}
     */
    private function requestWithRetry(
        string $method,
        string $url,
        array $headers = [],
        array $query = [],
        ?array $jsonBody = null,
    ): array {
        $maxRetries = max(0, (int) config('pluggy.max_retries', 3));
        $timeout = max(1, (int) config('pluggy.timeout_seconds', 15));

        for ($attempt = 0; $attempt <= $maxRetries; $attempt++) {
            $response = $this->transport->request($method, $url, $headers, $query, $jsonBody, $timeout);
            $status = $response['status'];

            if ($status >= 200 && $status < 300) {
                return $response;
            }

            $isRetryable = $status === 429 || $status >= 500;
            if (! $isRetryable || $attempt === $maxRetries) {
                throw new RuntimeException($this->sanitizeHttpError($status, $response['body']));
            }

            $retryAfter = (int) ($response['headers']['retry-after'] ?? 0);
            if ($retryAfter > 0 && $retryAfter <= 30 && ! app()->runningUnitTests()) {
                sleep($retryAfter);
            }
        }

        throw new RuntimeException('Falha inesperada na comunicação com a API Pluggy.');
    }

    private function sanitizeHttpError(int $status, string $body): string
    {
        $decoded = json_decode($body, true);
        $message = is_array($decoded) ? (string) ($decoded['message'] ?? $decoded['error'] ?? '') : '';
        $message = preg_replace('/(clientSecret|apiKey|X-API-KEY)["\':=\s]+[^\s,"}]+/i', '$1=[REDACTED]', $message) ?? '';

        return "Erro HTTP {$status} da API Pluggy".($message !== '' ? ": {$message}" : '.');
    }

    /**
     * @return array<string, mixed>
     */
    private function decodeJson(string $body): array
    {
        $decoded = json_decode($body, true);
        if (! is_array($decoded)) {
            throw new RuntimeException('Resposta JSON inválida da API Pluggy.');
        }

        return $decoded;
    }

    private function url(string $path): string
    {
        return rtrim((string) config('pluggy.base_url', 'https://api.pluggy.ai'), '/').$path;
    }
}
