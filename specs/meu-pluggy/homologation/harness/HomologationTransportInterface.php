<?php

declare(strict_types=1);

namespace BigDevZ\Homologation\Pluggy;

use SensitiveParameter;

interface HomologationTransportInterface
{
    /**
     * @param  array<string, string>  $headers
     * @return array{status: int, headers: array<string, string>, body: string}
     */
    public function send(string $method, #[SensitiveParameter] string $url, #[SensitiveParameter] array $headers = [], #[SensitiveParameter] ?string $body = null, int $timeoutMs = 5000): array;
}
