<?php

declare(strict_types=1);

namespace BigDevZ\Homologation\Pluggy;

use RuntimeException;
use SensitiveParameter;

final class HomologationCredentialVault
{
    public function __construct(
        #[SensitiveParameter] private string $clientId,
        #[SensitiveParameter] private string $clientSecret,
        #[SensitiveParameter] private string $itemId,
        #[SensitiveParameter] private ?string $accountId = null,
    ) {
        if (trim($clientId) === '' || trim($clientSecret) === '' || trim($itemId) === '') {
            throw new RuntimeException('CREDENTIALS_INCOMPLETE');
        }
    }

    public function clientId(): string
    {
        return $this->clientId;
    }

    public function clientSecret(): string
    {
        return $this->clientSecret;
    }

    public function itemId(): string
    {
        return $this->itemId;
    }

    public function accountId(): ?string
    {
        return $this->accountId;
    }

    public function sanitizeText(#[SensitiveParameter] string $text): string
    {
        // Mensagens arbitrárias podem conter dados sem rótulo ou em formato desconhecido.
        return 'DETAIL_REDACTED';
    }

    public function __debugInfo(): array
    {
        return [];
    }

    public function __serialize(): array
    {
        throw new RuntimeException('CREDENTIAL_SERIALIZATION_BLOCKED');
    }

    public function wipe(): void
    {
        $this->clientId = '';
        $this->clientSecret = '';
        $this->itemId = '';
        $this->accountId = null;
    }
}
