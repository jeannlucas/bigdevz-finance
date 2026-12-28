<?php

namespace Tests\Unit;

use App\Experimental\PluggyPoc\ExperimentalPluggyClient;
use App\Experimental\PluggyPoc\ExperimentalPluggyJsonDecoder;
use App\Experimental\PluggyPoc\ExperimentalPluggyTransactionNormalizer;
use App\Experimental\PluggyPoc\ExperimentalPluggyTransportInterface;
use App\Experimental\PluggyPoc\MockOnlyPluggyTransport;
use Illuminate\Http\Client\Response;
use JsonException;
use RuntimeException;
use Tests\TestCase;

class ExperimentalPluggyPocRemediationTest extends TestCase
{
    public function test_transport_isolation_rejects_missing_fixture_and_unauthorized_transport(): void
    {
        $transport = new MockOnlyPluggyTransport;
        $transport->registerFixture('GET', 'https://api.pluggy.ai/items/ok', MockOnlyPluggyTransport::jsonResponse(['id' => 'ok', 'status' => 'UPDATED']));

        $client = new ExperimentalPluggyClient(transport: $transport);
        $ok = $client->getItem('synth-key', 'ok');
        $this->assertTrue($ok['ok']);
        $this->assertCount(1, $transport->recordedRequests());

        // Sem fixture correspondente: falha segura sem fallback para HTTP real
        $missing = $client->getItem('synth-key', 'missing-fixture');
        $this->assertFalse($missing['ok']);
        $this->assertSame('PLG_INTERNAL_ERROR', $missing['error_code']);

        // Transporte arbitrário não-simulado é rejeitado na construção
        $arbitraryTransport = new class implements ExperimentalPluggyTransportInterface
        {
            public function send(string $method, string $url, array $data = [], array $headers = []): Response
            {
                throw new RuntimeException('Should never be called');
            }
        };

        $this->expectException(RuntimeException::class);
        new ExperimentalPluggyClient(transport: $arbitraryTransport);
    }

    public function test_retry_after_and_unexpected_exceptions_are_sanitized(): void
    {
        $headersToTest = [
            'Bearer SYNTH_TOKEN_ABC https://evil.example/leak',
            "10\r\nX-Injected: true",
            str_repeat('9', 200),
            'not-a-valid-date',
        ];

        foreach ($headersToTest as $rawHeader) {
            $transport = MockOnlyPluggyTransport::fromHandler(
                fn () => MockOnlyPluggyTransport::jsonResponse(['message' => 'Bad'], 400, ['Retry-After' => $rawHeader])
            );
            $client = new ExperimentalPluggyClient(maxRetries: 0, transport: $transport);
            $res = $client->getItem('synth-key', 'item-1');

            $this->assertFalse($res['ok']);
            $this->assertArrayNotHasKey('retry_after', $res);
            $this->assertNull($res['retry_after_seconds'] ?? null);
            $serialized = json_encode($res);
            $this->assertStringNotContainsString('SYNTH_TOKEN_ABC', $serialized);
            $this->assertStringNotContainsString('evil.example', $serialized);
            $this->assertStringNotContainsString('X-Injected', $serialized);
        }

        // Numérico válido e HTTP-date válida são normalizados para retry_after_seconds
        $numericTransport = MockOnlyPluggyTransport::fromHandler(
            fn () => MockOnlyPluggyTransport::jsonResponse(['message' => 'Rate'], 429, ['Retry-After' => '15'])
        );
        $numericClient = new ExperimentalPluggyClient(maxRetries: 0, transport: $numericTransport);
        $numericRes = $numericClient->getItem('synth-key', 'item-1');
        $this->assertSame(15, $numericRes['retry_after_seconds']);

        $dateTransport = MockOnlyPluggyTransport::fromHandler(
            fn () => MockOnlyPluggyTransport::jsonResponse(['message' => 'Rate'], 429, ['Retry-After' => 'Wed, 02 Dec 2026 12:00:30 GMT'])
        );
        $fixedClock = static fn (): int => strtotime('Wed, 02 Dec 2026 12:00:00 GMT') * 1000;
        $dateClient = new ExperimentalPluggyClient(maxRetries: 0, transport: $dateTransport, clock: $fixedClock);
        $dateRes = $dateClient->getItem('synth-key', 'item-1');
        $this->assertSame(30, $dateRes['retry_after_seconds']);

        // Exceção inesperada com segredo sintético não escapa da fronteira
        $throwingTransport = MockOnlyPluggyTransport::fromHandler(function (): Response {
            throw new \TypeError('Unexpected failure with SYNTH_SECRET_XYZ');
        });
        $throwingClient = new ExperimentalPluggyClient(maxRetries: 0, transport: $throwingTransport);
        $errRes = $throwingClient->getItem('synth-key', 'item-1');
        $this->assertFalse($errRes['ok']);
        $this->assertSame('PLG_INTERNAL_ERROR', $errRes['error_code']);
        $this->assertStringNotContainsString('SYNTH_SECRET_XYZ', json_encode($errRes));
    }

    public function test_json_decoder_rejects_duplicate_keys_and_enforces_limits(): void
    {
        // Objeto válido sem duplicidade e mesma chave em objetos distintos
        $valid = ExperimentalPluggyJsonDecoder::decodePreservingNumbers('{"a":{"amount":10.00},"b":{"amount":20.00},"note":"{\"amount\":1}"}');
        $this->assertSame('10.00', $valid['a']['amount']);
        $this->assertSame('20.00', $valid['b']['amount']);

        $duplicateCases = [
            '{"amount":10.00,"amount":99.99}',
            '{"amount":10.00,"\u0061mount":99.99}',
            '{"status":"PENDING","status":"POSTED"}',
            '{"nested":{"x":1,"x":2}}',
            str_repeat('[', 70).str_repeat(']', 70),
            '{invalid',
        ];

        foreach ($duplicateCases as $json) {
            try {
                ExperimentalPluggyJsonDecoder::decodePreservingNumbers($json);
                $this->fail("Expected JsonException for: {$json}");
            } catch (JsonException) {
                $this->addToAssertionCount(1);
            }
        }
    }

    public function test_transaction_evolution_preserves_pending_to_posted_and_flags_conflicts(): void
    {
        $transport = MockOnlyPluggyTransport::fromHandler(function (string $method, string $url) {
            if (str_contains($url, 'after=p2')) {
                return MockOnlyPluggyTransport::jsonResponse([
                    'results' => [
                        ['id' => 'tx-1', 'accountId' => 'acc-1', 'status' => 'POSTED', 'amount' => '100.00'],
                        ['id' => 'tx-2', 'accountId' => 'acc-1', 'status' => 'POSTED', 'amount' => '50.00'], // idêntica
                        ['id' => 'tx-3', 'accountId' => 'acc-1', 'status' => 'PENDING', 'amount' => '75.00'], // regressão ambígua
                    ],
                    'next' => null,
                ]);
            }

            return MockOnlyPluggyTransport::jsonResponse([
                'results' => [
                    ['id' => 'tx-1', 'accountId' => 'acc-1', 'status' => 'PENDING', 'amount' => '100.00'],
                    ['id' => 'tx-2', 'accountId' => 'acc-1', 'status' => 'POSTED', 'amount' => '50.00'],
                    ['id' => 'tx-3', 'accountId' => 'acc-1', 'status' => 'POSTED', 'amount' => '75.00'],
                ],
                'next' => '?accountId=acc-1&after=p2',
            ]);
        });

        $client = new ExperimentalPluggyClient(transport: $transport);
        $res = $client->listTransactions('synth-key', 'acc-1');

        $this->assertTrue($res['ok']);
        $this->assertSame(1, $res['duplicates_skipped']);
        $this->assertSame(1, $res['updated_count']);
        $this->assertSame(1, $res['conflicts_count']);
        $this->assertSame('POSTED', $res['transactions'][0]['status']);
        $this->assertTrue($res['transactions'][2]['_experimental_conflict_review']);
    }

    public function test_cursor_validation_and_total_retry_budget(): void
    {
        // Cursor objeto não gera TypeError e retorna envelope tipado
        $badCursorTransport = MockOnlyPluggyTransport::fromHandler(
            fn () => MockOnlyPluggyTransport::jsonResponse(['results' => [], 'next' => ['after' => 'obj']])
        );
        $client = new ExperimentalPluggyClient(transport: $badCursorTransport);
        $badCursorRes = $client->listTransactions('synth-key', 'acc-1');
        $this->assertFalse($badCursorRes['ok']);
        $this->assertSame('PLG_INVALID_CURSOR', $badCursorRes['error_code']);

        // Orçamento temporal total com relógio monotônico simulado
        $nowMs = 1000;
        $clock = static function () use (&$nowMs): int {
            return $nowMs;
        };
        $slowTransport = MockOnlyPluggyTransport::fromHandler(function () use (&$nowMs): Response {
            $nowMs += 1500; // excede maxBudgetMs = 1000

            return MockOnlyPluggyTransport::jsonResponse(['message' => 'Transient'], 503);
        });
        $budgetClient = new ExperimentalPluggyClient(
            maxRetries: 2,
            maxBudgetMs: 1000,
            transport: $slowTransport,
            sleeper: static function (int $ms) use (&$nowMs): void {
                $nowMs += $ms;
            },
            clock: $clock,
            jitterProvider: static fn (): int => 0,
        );
        $budgetRes = $budgetClient->getItem('synth-key', 'item-slow');
        $this->assertFalse($budgetRes['ok']);
        $this->assertSame('PLG_RETRY_BUDGET_EXCEEDED', $budgetRes['error_code']);
    }

    public function test_temporal_offsets_day_shift_and_missing_required_fields(): void
    {
        $normalizer = new ExperimentalPluggyTransactionNormalizer;

        // Offsets inválidos rejeitados
        foreach (['2026-03-01T00:00:00+00:99', '2026-03-01T00:00:00+24:00'] as $badDate) {
            $res = $normalizer->normalize([
                'id' => 't1', 'accountId' => 'acc-1', 'date' => $badDate,
                'amount' => '10.00', 'type' => 'DEBIT', 'status' => 'POSTED', 'currencyCode' => 'BRL', 'providerId' => 'p1',
            ], 'item-1');
            $this->assertFalse($res['ok']);
            $this->assertSame('invalid_timezone_offset', $res['reason']);
        }

        // Virada de dia UTC -> São Paulo sinaliza revisão e PENDING_REAL_VALIDATION
        $shifted = $normalizer->normalize([
            'id' => 't2', 'accountId' => 'acc-1', 'date' => '2026-03-01T00:00:00Z',
            'amount' => '10.00', 'type' => 'DEBIT', 'status' => 'POSTED', 'currencyCode' => 'BRL', 'providerId' => 'p2',
        ], 'item-1');
        $this->assertTrue($shifted['ok']);
        $this->assertTrue($shifted['temporal']['day_shifted']);
        $this->assertSame('PENDING_REAL_VALIDATION', $shifted['temporal']['real_semantics']);
        $this->assertTrue($shifted['needs_human_review']);
        $this->assertFalse($shifted['apt_for_settlement']);

        // Status e currencyCode ausentes são rejeitados
        $noStatus = $normalizer->normalize([
            'id' => 't3', 'accountId' => 'acc-1', 'date' => '2026-03-01',
            'amount' => '10.00', 'type' => 'DEBIT', 'currencyCode' => 'BRL',
        ], 'item-1');
        $this->assertFalse($noStatus['ok']);
        $this->assertSame('missing_status', $noStatus['reason']);

        $noCurrency = $normalizer->normalize([
            'id' => 't4', 'accountId' => 'acc-1', 'date' => '2026-03-01',
            'amount' => '10.00', 'type' => 'DEBIT', 'status' => 'POSTED',
        ], 'item-1');
        $this->assertFalse($noCurrency['ok']);
        $this->assertSame('missing_currency_code', $noCurrency['reason']);
    }
}
