<?php

declare(strict_types=1);

namespace BigDevZ\Homologation\Pluggy;

use CurlHandle;
use RuntimeException;
use SensitiveParameter;

/**
 * Cliente exclusivo de testes locais. O destino é fixado no loopback por conexão,
 * sem resolução do ambiente, proxy, URL fornecida pelo chamador ou redirects.
 */
final class HomologationLoopbackHttps
{
    public function __construct(private readonly int $port, private readonly string $testCa)
    {
        if ($port < 1 || $port > 65535 || ! is_file($testCa)) {
            throw new RuntimeException('INVALID_LOOPBACK_CONFIGURATION');
        }
    }

    public function receive(int $timeoutMs, #[SensitiveParameter] ?string $syntheticKey = null): array
    {
        if ($timeoutMs <= 0 || $timeoutMs > HomologationBudgetAndPolicy::DEFAULT_REQUEST_TIMEOUT_MS) {
            throw new RuntimeException('INVALID_TIMEOUT');
        }
        if ($syntheticKey !== null && ! preg_match('/\A[!-~]{1,4096}\z/', $syntheticKey)) {
            throw new RuntimeException('INVALID_TEST_HEADER');
        }

        $deadline = HomologationBudgetAndPolicy::nowMs() + $timeoutMs;
        $body = '';
        $overflow = false;
        $handle = curl_init('https://localhost:'.$this->port.'/sample');
        if (! $handle instanceof CurlHandle) {
            throw new RuntimeException('TRANSPORT_FAILURE');
        }

        try {
            $options = [
                CURLOPT_RESOLVE => ['localhost:'.$this->port.':127.0.0.1'],
                CURLOPT_PROTOCOLS => CURLPROTO_HTTPS,
                CURLOPT_PROXY => '',
                CURLOPT_SSL_VERIFYPEER => true,
                CURLOPT_SSL_VERIFYHOST => 2,
                CURLOPT_CAINFO => $this->testCa,
                CURLOPT_FOLLOWLOCATION => false,
                CURLOPT_MAXREDIRS => 0,
                CURLOPT_ENCODING => '',
                CURLOPT_HTTPHEADER => $syntheticKey === null ? [] : ['X-API-KEY: '.$syntheticKey],
                CURLOPT_WRITEFUNCTION => static function (CurlHandle $handle, #[SensitiveParameter] string $chunk) use (&$body, &$overflow, $deadline): int {
                    if (HomologationBudgetAndPolicy::nowMs() >= $deadline) {
                        return 0;
                    }
                    $bytes = strlen($chunk);
                    if ($bytes > HomologationBudgetAndPolicy::MAX_RESPONSE_BYTES - strlen($body)) {
                        $overflow = true;

                        return 0;
                    }
                    $body .= $chunk;

                    return $bytes;
                },
            ];
            if (! curl_setopt_array($handle, $options)) {
                throw new RuntimeException('TRANSPORT_FAILURE');
            }
            $remaining = $deadline - HomologationBudgetAndPolicy::nowMs();
            if ($remaining <= 0) {
                throw new RuntimeException('BUDGET_TIME_EXHAUSTED');
            }
            if (! curl_setopt_array($handle, [
                CURLOPT_TIMEOUT_MS => $remaining,
                CURLOPT_CONNECTTIMEOUT_MS => min($remaining, HomologationBudgetAndPolicy::DEFAULT_CONNECT_TIMEOUT_MS),
            ])) {
                throw new RuntimeException('TRANSPORT_FAILURE');
            }

            $received = curl_exec($handle);
            if (HomologationBudgetAndPolicy::nowMs() >= $deadline || curl_errno($handle) === CURLE_OPERATION_TIMEDOUT) {
                throw new RuntimeException('BUDGET_TIME_EXHAUSTED');
            }
            if ($overflow) {
                throw new RuntimeException('RESPONSE_TOO_LARGE');
            }
            if ($received === false) {
                throw new RuntimeException('TRANSPORT_FAILURE');
            }
            $status = (int) curl_getinfo($handle, CURLINFO_RESPONSE_CODE);
            if ($status >= 300 && $status < 400) {
                throw new RuntimeException('REDIRECT_BLOCKED');
            }

            return ['status' => $status, 'bytes' => strlen($body)];
        } finally {
            curl_close($handle);
        }
    }
}
