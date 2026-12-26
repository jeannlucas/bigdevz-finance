<?php

declare(strict_types=1);

namespace BigDevZ\Homologation\Pluggy;

use RuntimeException;
use SensitiveParameter;

require_once __DIR__.'/HomologationResponseValidator.php';

final class GuardedCurlHomologationTransport implements HomologationTransportInterface
{
    public function __construct(
        private readonly bool $externalEgressLocked = true,
        #[SensitiveParameter] private readonly ?string $explicitOwnerAuthorization = null,
        private readonly string $executionEnvironment = 'CP-01.HOM.0.2-PREPARATION',
    ) {}

    public function send(string $method, #[SensitiveParameter] string $url, #[SensitiveParameter] array $headers = [], #[SensitiveParameter] ?string $body = null, int $timeoutMs = 5000): array
    {
        if ($this->externalEgressLocked) {
            throw new RuntimeException('BLOCKED_EXTERNAL_EGRESS');
        }
        if ($this->executionEnvironment !== 'INDIVIDUAL_HOMOLOGATION_AUTHORIZED') {
            throw new RuntimeException('BLOCKED_ENVIRONMENT');
        }
        if ($this->explicitOwnerAuthorization === null || trim($this->explicitOwnerAuthorization) === '') {
            throw new RuntimeException('BLOCKED_MISSING_AUTHORIZATION');
        }

        self::assertAllowedUrl($url, $method);

        throw new RuntimeException('BLOCKED_SAFE_DEFAULT');
    }

    public static function assertAllowedUrl(#[SensitiveParameter] string $url, ?string $method = null): void
    {
        $parts = parse_url($url);
        if (! is_array($parts) || ($parts['scheme'] ?? null) !== 'https') {
            throw new RuntimeException('TLS_REQUIRED');
        }
        if (($parts['host'] ?? null) !== 'api.pluggy.ai' || isset($parts['port']) || isset($parts['user']) || isset($parts['pass']) || isset($parts['fragment'])) {
            throw new RuntimeException('HOST_NOT_ALLOWED');
        }

        $uuid = HomologationResponseValidator::UUID;
        $path = $parts['path'] ?? '';
        $query = $parts['query'] ?? null;
        $allowedMethod = match (true) {
            $path === '/auth' && $query === null => 'POST',
            preg_match('~\A/items/'.$uuid.'\z~', $path) === 1 && $query === null => 'GET',
            $path === '/accounts' && is_string($query) && preg_match('/\AitemId='.$uuid.'\z/', $query) => 'GET',
            $path === '/v2/transactions' && is_string($query) && preg_match('/\AaccountId='.$uuid.'(?:&after=[A-Za-z0-9%._~\-]{1,2048})?\z/', $query) => 'GET',
            default => null,
        };
        if ($allowedMethod === null || ($method !== null && $allowedMethod !== $method)) {
            throw new RuntimeException('ENDPOINT_NOT_ALLOWED');
        }
    }
}
