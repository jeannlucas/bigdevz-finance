<?php

namespace App\Services\Pluggy;

/**
 * Transporte sintético exclusivo para homologação local/testes (nunca ativo em produção).
 * Reproduz cenário representativo: Mercado Pago Conta Corrente (460 válidas)
 * e Cartão de Crédito (147 válidas, 9 pendentes, 12 em revisão) = 628 transações.
 */
class SyntheticPluggyHttpTransport implements PluggyHttpTransportInterface
{
    private const PAGE_SIZE = 100;

    private const NAMES = ['Ana Souza', 'Mercado Bom Preço', 'João da Silva', 'Oficina Central', 'Padaria Aurora', 'Carlos Lima', 'Clínica Vida'];

    public function request(
        string $method,
        string $url,
        array $headers = [],
        array $query = [],
        ?array $jsonBody = null,
        int $timeoutSeconds = 15,
    ): array {
        if (str_ends_with($url, '/auth')) {
            return $this->json(200, ['apiKey' => 'synthetic-api-key']);
        }

        if (preg_match('#/items/([^/?]+)$#', $url, $m)) {
            return $this->json(200, [
                'id' => $m[1],
                'connector' => ['id' => 201, 'name' => 'Mercado Pago'],
                'status' => 'UPDATED',
                'lastUpdatedAt' => now()->toIso8601String(),
            ]);
        }

        if (str_contains($url, '/accounts')) {
            return $this->json(200, [
                'results' => [
                    [
                        'id' => 'syn-mp-checking',
                        'type' => 'BANK',
                        'subtype' => 'CHECKING_ACCOUNT',
                        'name' => 'Mercado Pago Conta Corrente',
                        'balance' => 4520.75,
                        'currencyCode' => 'BRL',
                    ],
                    [
                        'id' => 'syn-mp-credit',
                        'type' => 'CREDIT',
                        'subtype' => 'CREDIT_CARD',
                        'name' => 'Mercado Pago Cartão de Crédito',
                        'balance' => 1280.40,
                        'currencyCode' => 'BRL',
                    ],
                ],
            ]);
        }

        if (str_ends_with($url, '/v2/transactions')) {
            $accountId = (string) ($query['accountId'] ?? '');
            $offset = max(0, (int) ($query['after'] ?? 0));

            $all = $accountId === 'syn-mp-credit'
                ? $this->creditTransactions()
                : $this->checkingTransactions();
            $from = (string) ($query['dateFrom'] ?? '');
            if ($from !== '') {
                $all = array_values(array_filter($all, static fn (array $row): bool => substr($row['date'], 0, 10) >= $from));
            }
            $nextOffset = $offset + self::PAGE_SIZE;

            return $this->json(200, [
                'results' => array_slice($all, $offset, self::PAGE_SIZE),
                'next' => $nextOffset < count($all)
                    ? '?'.http_build_query(['accountId' => $accountId, 'after' => (string) $nextOffset])
                    : null,
            ]);
        }

        return $this->json(404, ['message' => 'Not found']);
    }

    /**
     * @param  array<string, mixed>  $body
     * @return array{status: int, headers: array<string, string>, body: string}
     */
    private function json(int $status, array $body): array
    {
        return [
            'status' => $status,
            'headers' => [],
            'body' => json_encode($body, JSON_THROW_ON_ERROR),
        ];
    }

    /**
     * 460 transações válidas na conta corrente.
     *
     * @return array<int, array<string, mixed>>
     */
    private function checkingTransactions(): array
    {
        $rows = [];
        for ($i = 1; $i <= 460; $i++) {
            $isCredit = $i % 5 === 0;
            $rows[] = [
                'id' => sprintf('syn-chk-%04d', $i),
                'description' => $isCredit ? "Pix recebido cliente #{$i}" : "Pagamento Pix fornecedor #{$i}",
                'amount' => $isCredit ? 250.00 : -45.50,
                'date' => now()->subDays($i % 60)->toIso8601String(),
                'status' => 'POSTED',
                'type' => $isCredit ? 'CREDIT' : 'DEBIT',
                'currencyCode' => 'BRL',
                // Nem todo banco informa o nome: um terço vem sem.
                'paymentData' => $i % 3 === 0 ? null : [
                    'paymentMethod' => 'PIX',
                    ($isCredit ? 'payer' : 'receiver') => ['name' => self::NAMES[$i % count(self::NAMES)]],
                ],
            ];
        }

        return $rows;
    }

    /**
     * 147 válidas + 9 pendentes + 12 em revisão = 168 transações no cartão.
     *
     * @return array<int, array<string, mixed>>
     */
    private function creditTransactions(): array
    {
        $rows = [];
        for ($i = 1; $i <= 147; $i++) {
            $rows[] = [
                'id' => sprintf('syn-crd-ok-%04d', $i),
                'description' => "Compra cartão #{$i}",
                'amount' => -89.90,
                'date' => now()->subDays($i % 45)->toIso8601String(),
                'status' => 'POSTED',
                'type' => 'DEBIT',
                'currencyCode' => 'BRL',
            ];
        }
        for ($i = 1; $i <= 9; $i++) {
            $rows[] = [
                'id' => sprintf('syn-crd-pend-%04d', $i),
                'description' => "Compra pendente #{$i}",
                'amount' => -32.00,
                'date' => now()->subDays($i % 5)->toIso8601String(),
                'status' => 'PENDING',
                'type' => 'DEBIT',
                'currencyCode' => 'BRL',
            ];
        }
        for ($i = 1; $i <= 12; $i++) {
            $rows[] = [
                'id' => sprintf('syn-crd-rev-%04d', $i),
                'description' => "Estorno ou ajuste em revisão #{$i}",
                'amount' => 55.00,
                'date' => now()->subDays($i % 15)->toIso8601String(),
                'status' => 'POSTED',
                'type' => 'CREDIT',
                'currencyCode' => 'USD',
            ];
        }

        return $rows;
    }
}
