<?php

namespace App\Services\Pluggy;

/**
 * Transporte sintético exclusivo para homologação local/testes (nunca ativo em produção).
 * Reproduz cenário representativo: Mercado Pago Conta Corrente (460 válidas)
 * e Cartão de Crédito (147 válidas, 9 pendentes, 12 em revisão) = 628 transações.
 */
class SyntheticPluggyHttpTransport implements PluggyHttpTransportInterface
{
    public function request(string $method, string $url, array $headers = [], array $payload = []): array
    {
        if (str_ends_with($url, '/auth')) {
            return [
                'status' => 200,
                'body' => ['apiKey' => 'synthetic-api-key'],
            ];
        }

        if (preg_match('#/items/([^/?]+)$#', $url, $m)) {
            return [
                'status' => 200,
                'body' => [
                    'id' => $m[1],
                    'connector' => ['id' => 201, 'name' => 'Mercado Pago'],
                    'status' => 'UPDATED',
                    'lastUpdatedAt' => now()->toIso8601String(),
                ],
            ];
        }

        if (str_contains($url, '/accounts')) {
            return [
                'status' => 200,
                'body' => [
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
                ],
            ];
        }

        if (str_contains($url, '/transactions')) {
            parse_str((string) parse_url($url, PHP_URL_QUERY), $query);
            $accountId = (string) ($query['accountId'] ?? '');
            $page = max(1, (int) ($query['page'] ?? 1));
            $pageSize = max(1, min(100, (int) ($query['pageSize'] ?? 100)));

            $all = $accountId === 'syn-mp-credit'
                ? $this->creditTransactions()
                : $this->checkingTransactions();

            $total = count($all);
            $totalPages = (int) ceil($total / $pageSize);
            $offset = ($page - 1) * $pageSize;
            $slice = array_slice($all, $offset, $pageSize);

            return [
                'status' => 200,
                'body' => [
                    'page' => $page,
                    'total' => $total,
                    'totalPages' => $totalPages,
                    'results' => $slice,
                ],
            ];
        }

        return ['status' => 404, 'body' => ['message' => 'Not found']];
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
