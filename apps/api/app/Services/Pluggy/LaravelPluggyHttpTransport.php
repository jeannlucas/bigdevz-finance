<?php

namespace App\Services\Pluggy;

use Illuminate\Support\Facades\Http;

class LaravelPluggyHttpTransport implements PluggyHttpTransportInterface
{
    public function request(
        string $method,
        string $url,
        array $headers = [],
        array $query = [],
        ?array $jsonBody = null,
        int $timeoutSeconds = 15,
    ): array {
        $pending = Http::withHeaders($headers)
            ->timeout($timeoutSeconds)
            ->acceptJson();

        $options = [];
        if ($query !== []) {
            $options['query'] = $query;
        }
        if ($jsonBody !== null) {
            $options['json'] = $jsonBody;
        }

        $response = $pending->send($method, $url, $options);

        $flatHeaders = [];
        foreach ($response->headers() as $key => $values) {
            $flatHeaders[strtolower((string) $key)] = is_array($values) ? (string) ($values[0] ?? '') : (string) $values;
        }

        return [
            'status' => $response->status(),
            'headers' => $flatHeaders,
            'body' => $response->body(),
        ];
    }
}
