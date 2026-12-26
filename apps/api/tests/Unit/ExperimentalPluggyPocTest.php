<?php

namespace Tests\Unit;

use App\Domain\Receivables\Money;
use App\Experimental\PluggyPoc\ExperimentalPluggyClient;
use App\Experimental\PluggyPoc\ExperimentalPluggyMoneyParser;
use App\Experimental\PluggyPoc\ExperimentalPluggyTransactionNormalizer;
use App\Experimental\PluggyPoc\MockOnlyPluggyTransport;
use App\Services\Reconciliation\NormalizedBankTransaction;
use Illuminate\Http\Client\ConnectionException;
use Tests\TestCase;

class ExperimentalPluggyPocTest extends TestCase
{
    protected function setUp(): void
    {
        parent::setUp();
    }

    public function test_simulated_authentication_handles_success_and_failures(): void
    {
        $authCalls = 0;
        $transport = MockOnlyPluggyTransport::fromHandler(function () use (&$authCalls) {
            $authCalls++;

            return match ($authCalls) {
                1 => MockOnlyPluggyTransport::jsonResponse(['apiKey' => 'synthetic-api-key-123'], 200),
                2 => MockOnlyPluggyTransport::jsonResponse(['message' => 'Invalid credentials'], 401),
                default => MockOnlyPluggyTransport::jsonResponse(['invalid' => true], 200),
            };
        });

        $client = new ExperimentalPluggyClient(transport: $transport);

        $ok = $client->authenticate('synth-client-id', 'synth-client-secret');
        $this->assertTrue($ok['ok']);
        $this->assertSame('synthetic-api-key-123', $ok['api_key']);
        $this->assertSame(7200, $ok['expires_in_seconds']);

        $unauth = $client->authenticate('bad-id', 'bad-secret');
        $this->assertFalse($unauth['ok']);
        $this->assertSame('auth_error', $unauth['category']);
        $this->assertSame(401, $unauth['status']);

        $malformed = $client->authenticate('synth-client-id', 'synth-client-secret');
        $this->assertFalse($malformed['ok']);
        $this->assertSame('contract_error', $malformed['category']);
    }

    public function test_items_and_accounts_endpoints_parse_documented_states(): void
    {
        $transport = MockOnlyPluggyTransport::fromHandler(function (string $method, string $url) {
            return match ($url) {
                'https://api.pluggy.ai/items/item-ok' => MockOnlyPluggyTransport::jsonResponse([
                    'id' => 'item-ok',
                    'status' => 'UPDATED',
                    'executionStatus' => 'SUCCESS',
                ], 200),
                'https://api.pluggy.ai/items/item-err' => MockOnlyPluggyTransport::jsonResponse([
                    'id' => 'item-err',
                    'status' => 'LOGIN_ERROR',
                    'executionStatus' => 'INVALID_CREDENTIALS',
                ], 200),
                'https://api.pluggy.ai/accounts' => MockOnlyPluggyTransport::jsonResponse([
                    'results' => [
                        ['id' => 'acc-1', 'type' => 'BANK', 'name' => 'Conta PF', 'balance' => 1500.50],
                        ['id' => 'acc-2', 'type' => 'BANK', 'name' => 'Conta PJ', 'balance' => -200.00],
                    ],
                ], 200),
                default => null,
            };
        });

        $client = new ExperimentalPluggyClient(transport: $transport);

        $itemOk = $client->getItem('synth-key', 'item-ok');
        $this->assertTrue($itemOk['ok']);
        $this->assertSame('UPDATED', $itemOk['body']['status']);

        $itemErr = $client->getItem('synth-key', 'item-err');
        $this->assertTrue($itemErr['ok']);
        $this->assertSame('LOGIN_ERROR', $itemErr['body']['status']);

        $accounts = $client->getAccounts('synth-key', 'item-ok');
        $this->assertTrue($accounts['ok']);
        $this->assertCount(2, $accounts['body']['results']);
    }

    public function test_v2_transactions_cursor_pagination_and_loop_protection(): void
    {
        $transport = MockOnlyPluggyTransport::fromHandler(function (string $method, string $url) {
            if (str_contains($url, 'after=cursor-2')) {
                return MockOnlyPluggyTransport::jsonResponse([
                    'results' => [['id' => 'tx-2', 'amount' => '20.00']],
                    'next' => null,
                ], 200);
            }
            if (str_contains($url, 'accountId=acc-loop')) {
                return MockOnlyPluggyTransport::jsonResponse([
                    'results' => [['id' => 'tx-loop', 'amount' => '1.00']],
                    'next' => '?accountId=acc-loop',
                ], 200);
            }

            return MockOnlyPluggyTransport::jsonResponse([
                'results' => [['id' => 'tx-1', 'amount' => '10.99']],
                'next' => '?accountId=acc-1&after=cursor-2',
            ], 200);
        });

        $client = new ExperimentalPluggyClient(transport: $transport);

        $paginated = $client->listTransactions('synth-key', 'acc-1');
        $this->assertTrue($paginated['ok'], json_encode($paginated));
        $this->assertSame(2, $paginated['pages_fetched']);
        $this->assertCount(2, $paginated['transactions']);

        $loop = $client->listTransactions('synth-key', 'acc-loop');
        $this->assertFalse($loop['ok']);
        $this->assertSame('cursor_loop_detected', $loop['category']);
    }

    public function test_money_parser_preserves_exact_cents_and_quarantines_edge_cases(): void
    {
        $parser = new ExperimentalPluggyMoneyParser;

        $this->assertSame(1, $parser->parseToCents('0.01')['cents']);
        $this->assertSame(10, $parser->parseToCents('0.10')['cents']);
        $this->assertSame(29, $parser->parseToCents('0.29')['cents']);
        $this->assertSame(1099, $parser->parseToCents('10.99')['cents']);
        $this->assertSame(10001, $parser->parseToCents('100.01')['cents']);
        $this->assertSame(-5025, $parser->parseToCents('-50.25')['cents']);
        $this->assertSame(1000, $parser->parseToCents('1e1')['cents']);

        $this->assertFalse($parser->parseToCents('10.999')['ok']);
        $this->assertSame('excessive_precision', $parser->parseToCents('10.999')['reason']);

        $this->assertFalse($parser->parseToCents('10.00', 'USD')['ok']);
        $this->assertSame('unsupported_currency', $parser->parseToCents('10.00', 'USD')['reason']);

        $overflow = (string) (Money::MAX_CENTS + 1);
        $this->assertFalse($parser->parseToCents($overflow)['ok']);
    }

    public function test_normalizer_maps_to_dto_and_applies_conservative_rules(): void
    {
        $normalizer = new ExperimentalPluggyTransactionNormalizer;

        // 1. Crédito POSTED compatível com NormalizedBankTransaction
        $credit = $normalizer->normalize([
            'id' => 'obs-1',
            'accountId' => 'acc-1',
            'date' => '2026-12-01T10:00:00Z',
            'description' => 'PIX RECEBIDO CLIENTE',
            'amount' => '250.50',
            'type' => 'CREDIT',
            'status' => 'POSTED',
            'currencyCode' => 'BRL',
            'providerId' => 'prov-1',
        ], 'item-1');

        $this->assertTrue($credit['ok']);
        $this->assertInstanceOf(NormalizedBankTransaction::class, $credit['dto']);
        $this->assertSame(25050, $credit['dto']->amountCents);
        $this->assertSame('credit', $credit['dto']->type);
        $this->assertTrue($credit['apt_for_settlement']);
        $this->assertFalse($credit['needs_human_review']);

        // 2. Transação PENDING não é apta para liquidação
        $pending = $normalizer->normalize([
            'id' => 'obs-2',
            'accountId' => 'acc-1',
            'date' => '2026-12-01',
            'description' => 'COMPRA CARTAO',
            'amount' => '50.00',
            'type' => 'DEBIT',
            'status' => 'PENDING',
            'currencyCode' => 'BRL',
            'providerId' => 'prov-2',
        ], 'item-1');

        $this->assertTrue($pending['ok']);
        $this->assertFalse($pending['apt_for_settlement']);
        $this->assertTrue($pending['needs_human_review']);

        // 3. Transferência PF/PJ com metadado explícito não é classificada automaticamente como receita/despesa
        $transfer = $normalizer->normalize([
            'id' => 'obs-3',
            'accountId' => 'acc-1',
            'date' => '2026-12-01',
            'description' => 'TED MESMA TITULARIDADE PF PJ',
            'category' => 'Transfer',
            'amount' => '1000.00',
            'type' => 'DEBIT',
            'status' => 'POSTED',
            'currencyCode' => 'BRL',
            'providerId' => 'prov-3',
        ], 'item-1');

        $this->assertTrue($transfer['ok']);
        $this->assertSame('transfer_candidate', $transfer['classification']);
        $this->assertTrue($transfer['needs_human_review']);
    }

    public function test_resilience_retries_transient_429_and_stops_on_permanent_400(): void
    {
        $retryCalls = 0;
        $transport = MockOnlyPluggyTransport::fromHandler(function (string $method, string $url) use (&$retryCalls) {
            if ($url === 'https://api.pluggy.ai/items/item-retry') {
                $retryCalls++;

                return $retryCalls === 1
                    ? MockOnlyPluggyTransport::jsonResponse(['message' => 'Too Many Requests'], 429, ['Retry-After' => '1'])
                    : MockOnlyPluggyTransport::jsonResponse(['id' => 'item-retry', 'status' => 'UPDATED'], 200);
            }

            if ($url === 'https://api.pluggy.ai/items/item-bad') {
                return MockOnlyPluggyTransport::jsonResponse(['message' => 'Bad Request'], 400);
            }

            return null;
        });

        $client = new ExperimentalPluggyClient(maxRetries: 2, transport: $transport, sleeper: static function (int $ms): void {});

        $recovered = $client->getItem('synth-key', 'item-retry');
        $this->assertTrue($recovered['ok']);
        $this->assertSame('UPDATED', $recovered['body']['status']);

        $permanent = $client->getItem('synth-key', 'item-bad');
        $this->assertFalse($permanent['ok']);
        $this->assertSame('permanent_error', $permanent['category']);
        $this->assertSame(1, $permanent['attempts']);
    }

    public function test_raw_json_monetary_precision_preserves_exact_decimals_and_quarantines_excess(): void
    {
        $rawBody = '{"results":['
            .'{"id":"tx-1","accountId":"acc-1","date":"2026-12-01","type":"CREDIT","status":"POSTED","currencyCode":"BRL","providerId":"p1","amount":0.01},'
            .'{"id":"tx-2","accountId":"acc-1","date":"2026-12-01","type":"CREDIT","status":"POSTED","currencyCode":"BRL","providerId":"p2","amount":0.10},'
            .'{"id":"tx-3","accountId":"acc-1","date":"2026-12-01","type":"CREDIT","status":"POSTED","currencyCode":"BRL","providerId":"p3","amount":0.29},'
            .'{"id":"tx-4","accountId":"acc-1","date":"2026-12-01","type":"CREDIT","status":"POSTED","currencyCode":"BRL","providerId":"p4","amount":10.990},'
            .'{"id":"tx-5","accountId":"acc-1","date":"2026-12-01","type":"CREDIT","status":"POSTED","currencyCode":"BRL","providerId":"p5","amount":10.999},'
            .'{"id":"tx-6","accountId":"acc-1","date":"2026-12-01","type":"DEBIT","status":"POSTED","currencyCode":"BRL","providerId":"p6","amount":-100.01},'
            .'{"id":"tx-7","accountId":"acc-1","date":"2026-12-01","type":"CREDIT","status":"POSTED","currencyCode":"BRL","providerId":"p7","amount":1e-2},'
            .'{"id":"tx-8","accountId":"acc-1","date":"2026-12-01","type":"CREDIT","status":"POSTED","currencyCode":"BRL","providerId":"p8","amount":1e-3},'
            .'{"id":"tx-9","accountId":"acc-1","date":"2026-12-01","type":"CREDIT","status":"POSTED","currencyCode":"BRL","providerId":"p9","amount":1.234e2},'
            .'{"id":"tx-10","accountId":"acc-1","date":"2026-12-01","type":"CREDIT","status":"POSTED","currencyCode":"BRL","providerId":"p10","amount":999999999999.99},'
            .'{"id":"tx-11","accountId":"acc-1","date":"2026-12-01","type":"CREDIT","status":"POSTED","currencyCode":"BRL","providerId":"p11","amount":1000000000000.00},'
            .'{"id":"tx-12","accountId":"acc-1","date":"2026-12-01","type":"CREDIT","status":"POSTED","currencyCode":"USD","providerId":"p12","amount":10.00},'
            .'{"id":"tx-13","accountId":"acc-1","date":"2026-12-01","type":"CREDIT","status":"POSTED","currencyCode":"BRL","providerId":"p13","amount":1e25}'
            .'],"next":null}';

        $transport = MockOnlyPluggyTransport::fromHandler(fn () => MockOnlyPluggyTransport::jsonResponse($rawBody, 200));

        $client = new ExperimentalPluggyClient(transport: $transport);
        $normalizer = new ExperimentalPluggyTransactionNormalizer;

        $res = $client->listTransactions('synth-key', 'acc-1');
        $this->assertTrue($res['ok']);
        $txs = $res['transactions'];

        $this->assertSame(1, $normalizer->normalize($txs[0], 'item-1')['dto']->amountCents);
        $this->assertSame(10, $normalizer->normalize($txs[1], 'item-1')['dto']->amountCents);
        $this->assertSame(29, $normalizer->normalize($txs[2], 'item-1')['dto']->amountCents);
        $this->assertSame(1099, $normalizer->normalize($txs[3], 'item-1')['dto']->amountCents);
        $this->assertSame('excessive_precision', $normalizer->normalize($txs[4], 'item-1')['reason']);
        $this->assertSame(10001, $normalizer->normalize($txs[5], 'item-1')['dto']->amountCents);
        $this->assertSame(1, $normalizer->normalize($txs[6], 'item-1')['dto']->amountCents);
        $this->assertSame('excessive_precision', $normalizer->normalize($txs[7], 'item-1')['reason']);
        $this->assertSame(12340, $normalizer->normalize($txs[8], 'item-1')['dto']->amountCents);
        $this->assertSame(Money::MAX_CENTS, $normalizer->normalize($txs[9], 'item-1')['dto']->amountCents);
        $this->assertSame('exceeds_max_cents', $normalizer->normalize($txs[10], 'item-1')['reason']);
        $this->assertSame('unsupported_currency', $normalizer->normalize($txs[11], 'item-1')['reason']);
        $this->assertSame('excessive_exponent', $normalizer->normalize($txs[12], 'item-1')['reason']);

        $parser = new ExperimentalPluggyMoneyParser;
        $this->assertSame('float_input_forbidden', $parser->parseToCents(10.99)['reason']);
    }

    public function test_resilience_backoff_jitter_retry_after_and_pagination_resume(): void
    {
        $slept = [];

        $cursor2Calls = 0;
        $transport = MockOnlyPluggyTransport::fromHandler(function (string $method, string $url) use (&$cursor2Calls) {
            if (str_contains($url, 'after=cursor-2')) {
                $cursor2Calls++;

                return match ($cursor2Calls) {
                    1 => MockOnlyPluggyTransport::jsonResponse(['message' => 'Rate limited'], 429, ['Retry-After' => '2']),
                    2 => MockOnlyPluggyTransport::jsonResponse(['message' => 'Rate limited'], 429, ['Retry-After' => '2']),
                    default => MockOnlyPluggyTransport::jsonResponse([
                        'results' => [
                            ['id' => 'tx-1', 'amount' => '10.00'],
                            ['id' => 'tx-2', 'amount' => '20.00'],
                        ],
                        'next' => null,
                    ], 200),
                };
            }

            return MockOnlyPluggyTransport::jsonResponse([
                'results' => [['id' => 'tx-1', 'amount' => '10.00']],
                'next' => '?accountId=acc-1&after=cursor-2',
            ], 200);
        });

        // 1. Orçamento curto interrompe quando Retry-After (2000ms) excede maxBudgetMs (1000ms)
        $shortBudgetClient = new ExperimentalPluggyClient(
            maxRetries: 2,
            maxBudgetMs: 1000,
            transport: $transport,
            sleeper: function (int $ms) use (&$slept): void {
                $slept[] = $ms;
            },
            jitterProvider: fn (int $max): int => 0,
        );

        $interrupted = $shortBudgetClient->listTransactions('synth-key', 'acc-1');
        $this->assertFalse($interrupted['ok']);
        $this->assertSame('retry_budget_exceeded', $interrupted['category']);
        $this->assertSame('?accountId=acc-1&after=cursor-2', $interrupted['resume_next']);
        $this->assertSame(1, $interrupted['pages_fetched']);
        $this->assertCount(1, $interrupted['transactions']);

        // 2. Retomada pelo cursor preservado com orçamento suficiente e deduplicação entre páginas
        $resumeClient = new ExperimentalPluggyClient(
            maxRetries: 2,
            maxBudgetMs: 5000,
            transport: $transport,
            sleeper: function (int $ms) use (&$slept): void {
                $slept[] = $ms;
            },
            jitterProvider: fn (int $max): int => 0,
        );

        $resumed = $resumeClient->listTransactions('synth-key', 'acc-1', resumeNext: $interrupted['resume_next']);
        $this->assertTrue($resumed['ok']);
        $this->assertSame(1, $resumed['pages_fetched']);
        $this->assertSame(0, $resumed['duplicates_skipped']);
        $this->assertCount(2, $resumed['transactions']);
    }

    public function test_temporal_validation_rejects_invalid_dates_and_converts_utc_to_sao_paulo(): void
    {
        $normalizer = new ExperimentalPluggyTransactionNormalizer;

        $validLeap = $normalizer->normalize([
            'id' => 'd1', 'accountId' => 'acc-1', 'date' => '2024-02-29',
            'amount' => '10.00', 'type' => 'CREDIT', 'status' => 'POSTED', 'currencyCode' => 'BRL', 'providerId' => 'p1',
        ], 'item-1');
        $this->assertTrue($validLeap['ok']);
        $this->assertSame('2024-02-29', $validLeap['dto']->postedAt);

        $invalidLeap = $normalizer->normalize([
            'id' => 'd2', 'accountId' => 'acc-1', 'date' => '2026-02-29',
            'amount' => '10.00', 'type' => 'CREDIT', 'status' => 'POSTED', 'currencyCode' => 'BRL', 'providerId' => 'p2',
        ], 'item-1');
        $this->assertFalse($invalidLeap['ok']);
        $this->assertSame('invalid_date', $invalidLeap['reason']);

        $utcMidnight = $normalizer->normalize([
            'id' => 'd3', 'accountId' => 'acc-1', 'date' => '2026-03-01T01:30:00Z',
            'amount' => '10.00', 'type' => 'CREDIT', 'status' => 'POSTED', 'currencyCode' => 'BRL', 'providerId' => 'p3',
        ], 'item-1');
        $this->assertTrue($utcMidnight['ok']);
        $this->assertSame('2026-02-28', $utcMidnight['dto']->postedAt);
    }

    public function test_error_sanitization_never_exposes_synthetic_secrets_and_revocation_discards_stale_sync(): void
    {
        $transport = MockOnlyPluggyTransport::fromHandler(function (string $method, string $url) {
            if ($url === 'https://api.pluggy.ai/items/secret-leak') {
                throw new ConnectionException('cURL error: https://api.pluggy.ai?apiKey=SYNTH_SECRET_999');
            }

            return MockOnlyPluggyTransport::jsonResponse([
                'results' => [['id' => 'tx-rev', 'amount' => '50.00']],
                'next' => null,
            ], 200);
        });

        $client = new ExperimentalPluggyClient(maxRetries: 0, transport: $transport);
        $err = $client->getItem('synth-key', 'secret-leak');
        $this->assertFalse($err['ok']);
        $this->assertSame('PLG_CONNECTION_ERROR', $err['error_code']);
        $this->assertStringNotContainsString('SYNTH_SECRET_999', json_encode($err));

        $generation = 1;
        $revoked = $client->listTransactions('synth-key', 'acc-1', consentGenerationProvider: function () use (&$generation): int {
            $current = $generation;
            $generation = 2;

            return $current;
        });

        $this->assertFalse($revoked['ok']);
        $this->assertSame('consent_revoked_during_sync', $revoked['category']);
        $this->assertSame([], $revoked['transactions']);
    }
}
