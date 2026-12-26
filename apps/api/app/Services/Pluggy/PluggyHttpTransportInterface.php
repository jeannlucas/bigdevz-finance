<?php

namespace App\Services\Pluggy;

interface PluggyHttpTransportInterface
{
    /**
     * @param  array<string, string>  $headers
     * @param  array<string, mixed>  $query
     * @param  array<string, mixed>|null  $jsonBody
     * @return array{status: int, headers: array<string, string>, body: string}
     */
    public function request(
        string $method,
        string $url,
        array $headers = [],
        array $query = [],
        ?array $jsonBody = null,
        int $timeoutSeconds = 15,
    ): array;
}
