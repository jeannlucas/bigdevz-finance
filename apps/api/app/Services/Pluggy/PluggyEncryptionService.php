<?php

namespace App\Services\Pluggy;

use App\Models\PluggyConnection;
use Illuminate\Encryption\Encrypter;
use RuntimeException;

class PluggyEncryptionService
{
    public function currentVersion(): int
    {
        return (int) config('pluggy.encryption_key_version', 1);
    }

    /**
     * @return array{ciphertext: string, version: int}
     */
    public function encrypt(string $plaintext, ?int $version = null): array
    {
        $targetVersion = $version ?? $this->currentVersion();
        $encrypter = $this->encrypterForVersion($targetVersion);

        return [
            'ciphertext' => $encrypter->encryptString($plaintext),
            'version' => $targetVersion,
        ];
    }

    public function decrypt(string $ciphertext, int $version): string
    {
        return $this->encrypterForVersion($version)->decryptString($ciphertext);
    }

    public function rotateConnectionKeys(PluggyConnection $connection, ?int $targetVersion = null): PluggyConnection
    {
        $nextVersion = $targetVersion ?? $this->currentVersion();
        if ($connection->encryption_key_version === $nextVersion) {
            return $connection;
        }

        if ($connection->client_id_encrypted !== null) {
            $clientId = $this->decrypt($connection->client_id_encrypted, $connection->encryption_key_version);
            $connection->client_id_encrypted = $this->encrypt($clientId, $nextVersion)['ciphertext'];
        }

        if ($connection->client_secret_encrypted !== null) {
            $clientSecret = $this->decrypt($connection->client_secret_encrypted, $connection->encryption_key_version);
            $connection->client_secret_encrypted = $this->encrypt($clientSecret, $nextVersion)['ciphertext'];
        }

        $connection->encryption_key_version = $nextVersion;
        $connection->save();

        return $connection;
    }

    private function encrypterForVersion(int $version): Encrypter
    {
        $keys = config('pluggy.encryption_keys', []);
        $rawKey = $keys[$version] ?? null;

        if (! is_string($rawKey) || trim($rawKey) === '') {
            throw new RuntimeException("Chave de criptografia Pluggy ausente para a versão v{$version}.");
        }

        $normalized = $this->normalizeKey($rawKey);

        return new Encrypter($normalized, 'aes-256-cbc');
    }

    private function normalizeKey(string $rawKey): string
    {
        if (str_starts_with($rawKey, 'base64:')) {
            $decoded = base64_decode(substr($rawKey, 7), true);
            if ($decoded !== false && strlen($decoded) === 32) {
                return $decoded;
            }
        }

        if (strlen($rawKey) === 32) {
            return $rawKey;
        }

        return hash('sha256', $rawKey, true);
    }
}
