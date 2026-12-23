<?php

namespace Tests\Unit;

use App\Experimental\PluggyPoc\ExperimentalPluggyClient;
use App\Experimental\PluggyPoc\ExperimentalPluggyJsonDecoder;
use App\Experimental\PluggyPoc\ExperimentalPluggyJsonNumber;
use App\Experimental\PluggyPoc\ExperimentalPluggyTransactionNormalizer;
use App\Experimental\PluggyPoc\MockOnlyPluggyTransport;
use Illuminate\Http\Client\Response;
use JsonException;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\TestCase;
use stdClass;

final class ExperimentalPluggyPocCheckpointSixTest extends TestCase
{
    private const NEXT = '?accountId=a&after=p2';

    private const BASE = [
        'id' => 't', 'accountId' => 'a', 'date' => '2026-01-15', 'amount' => '1.00',
        'type' => 'DEBIT', 'status' => 'POSTED', 'currencyCode' => 'BRL', 'providerId' => 'p',
    ];

    protected function setUp(): void
    {
        parent::setUp();

        $app = require __DIR__.'/../../bootstrap/app.php';
        $app->detectEnvironment(static fn (): string => 'testing');
    }

    public static function observations(): array
    {
        return [
            'débito para crédito' => [[], ['type' => 'CREDIT'], 0, 0, 1],
            'crédito para débito' => [['type' => 'CREDIT'], [], 0, 0, 1],
            'evolução' => [['status' => 'PENDING'], [], 0, 1, 0],
            'regressão' => [[], ['status' => 'PENDING'], 0, 0, 1],
            'repetição' => [[], [], 1, 0, 0],
            'valor equivalente' => [[], ['amount' => '1e0'], 1, 0, 0],
            'valor alterado' => [[], ['amount' => '1.01'], 0, 0, 1],
            'moeda' => [['status' => 'PENDING', 'currencyCode' => 'USD'], [], 0, 0, 1],
            'data' => [[], ['date' => '2026-01-16'], 0, 0, 1],
            'descrição' => [[], ['description' => 'changed'], 0, 0, 1],
            'transferência' => [[], ['category' => 'transfer'], 0, 0, 1],
            'conta distinta' => [[], ['accountId' => 'b'], 0, 0, 0],
            'pendentes conflitantes' => [['status' => 'PENDING'], ['status' => 'PENDING', 'type' => 'CREDIT'], 0, 0, 1],
        ];
    }

    #[DataProvider('observations')]
    public function test_observations_preserve_conflicts_and_block_settlement(array $first, array $second, int $duplicates, int $updates, int $conflicts): void
    {
        $first = array_replace(self::BASE, $first);
        $second = array_replace(self::BASE, $second);
        $transport = $this->transport([$this->page([$first], self::NEXT), $this->page([$second])]);
        $result = (new ExperimentalPluggyClient(transport: $transport))->listTransactions('synthetic', 'a');

        $this->assertTrue($result['ok']);
        $this->assertCount(2, $transport->recordedRequests());
        $this->assertSame($duplicates, $result['duplicates_skipped']);
        $this->assertSame($updates, $result['updated_count']);
        $this->assertSame($conflicts, $result['conflicts_count']);
        $expected = $duplicates ? [$first] : ($updates ? [$second] : [$first, $second]);
        $normalizer = new ExperimentalPluggyTransactionNormalizer;
        $this->assertCount(count($expected), $result['transactions']);
        foreach ($result['transactions'] as $index => $observation) {
            $this->assertSame($conflicts > 0, $observation['_experimental_conflict_review'] ?? false);
            if ($conflicts > 0) {
                $this->assertContains($observation['_experimental_conflict_reason'] ?? null, ['financial_conflict', 'state_regression', 'attributes_changed']);
            }
            unset($observation['_experimental_conflict_review'], $observation['_experimental_conflict_reason']);
            $this->assertSame($expected[$index], $observation);
            $normalized = $normalizer->normalize($result['transactions'][$index], 'synthetic-item');
            if ($observation['currencyCode'] === 'USD') {
                $this->assertSame('unsupported_currency', $normalized['reason']);
                $this->assertTrue($normalized['needs_human_review']);
                $this->assertFalse($normalized['apt_for_settlement']);

                continue;
            }
            $this->assertTrue($normalized['ok']);
            $this->assertSame(strtolower($observation['type']), $normalized['dto']->type);
            $this->assertSame($conflicts > 0, $normalized['needs_human_review']);
            $this->assertSame($conflicts > 0, $normalized['conflict_review'] ?? false);
            $this->assertSame($conflicts === 0, $normalized['apt_for_settlement']);
        }
    }

    public function test_conflict_after_resume_preserves_both_observations_and_survives_later_evolution(): void
    {
        $pending = array_replace(self::BASE, ['status' => 'PENDING']);
        $conflict = array_replace(self::BASE, ['type' => 'CREDIT']);
        $first = $this->transport([$this->page([$pending], self::NEXT)]);
        $started = (new ExperimentalPluggyClient(transport: $first))->listTransactions('synthetic', 'a', maxPages: 1);
        $second = $this->transport([$this->page([$conflict, self::BASE, $conflict])]);
        $resumed = (new ExperimentalPluggyClient(transport: $second))->listTransactions(
            'synthetic', 'a', resumeNext: $started['resume_next'], priorTransactions: $started['transactions'],
        );

        $this->assertTrue($resumed['ok']);
        $this->assertCount(1, $second->recordedRequests());
        $this->assertSame(1, $resumed['duplicates_skipped']);
        $this->assertSame(0, $resumed['updated_count']);
        $this->assertCount(3, $resumed['transactions']);
        $this->assertSame('ambiguous_order', $resumed['transactions'][2]['_experimental_conflict_reason']);
        foreach ($resumed['transactions'] as $observation) {
            $normalized = (new ExperimentalPluggyTransactionNormalizer)->normalize($observation, 'synthetic-item');
            $this->assertTrue($normalized['needs_human_review']);
            $this->assertFalse($normalized['apt_for_settlement']);
        }
    }

    public static function pages(): array
    {
        return [
            'textual' => ['{"results":[],"next":"after=last"}', true, 2],
            'numérico' => ['{"results":[],"next":123}', false, 1],
            'científico' => ['{"results":[],"next":1e2}', false, 1],
            'booleano' => ['{"results":[],"next":true}', false, 1],
            'array cursor' => ['{"results":[],"next":[]}', false, 1],
            'objeto cursor' => ['{"results":[],"next":{}}', false, 1],
            'null cursor' => ['{"results":[],"next":null}', true, 1],
            'ausente cursor' => ['{"results":[]}', true, 1],
            'vazio cursor' => ['{"results":[],"next":""}', false, 1],
            'limite cursor' => [json_encode(['results' => [], 'next' => str_repeat('x', 2048)]), true, 2],
            'acima do limite bruto' => [json_encode(['results' => [], 'next' => str_repeat('x', 2048).' ']), false, 1],
            'objeto vazio' => ['{"results":{},"next":null}', false, 1],
            'objeto numérico' => ['{"results":{"0":{}}}', false, 1],
            'string results' => ['{"results":"[]"}', false, 1],
            'null results' => ['{"results":null}', false, 1],
            'ausente results' => ['{"next":null}', false, 1],
            'repetido' => ['{"results":[],"next":"?accountId=a"}', false, 1],
        ];
    }

    #[DataProvider('pages')]
    public function test_page_contract_preserves_json_types_and_dispatch_count(string $raw, bool $ok, int $calls): void
    {
        $transport = $this->transport([MockOnlyPluggyTransport::jsonResponse($raw), $this->page([])]);
        $result = (new ExperimentalPluggyClient(transport: $transport))->listTransactions('synthetic', 'a');

        $this->assertSame($ok, $result['ok']);
        $this->assertCount($calls, $transport->recordedRequests());
        $this->assertSame([], $result['transactions']);
        if (! $ok) {
            $this->assertContains($result['category'], ['invalid_cursor', 'contract_error', 'cursor_loop_detected']);
            if ($result['category'] !== 'cursor_loop_detected') {
                $this->assertSame(0, $result['pages_fetched']);
                $this->assertSame('?accountId=a', $result['resume_next']);
            }
        }
    }

    public function test_invalid_row_does_not_partially_accept_or_advance_page(): void
    {
        $new = array_replace(self::BASE, ['id' => 'new']);
        $transport = $this->transport([$this->page([self::BASE], self::NEXT), $this->page([$new, false], 'after=last')]);
        $result = (new ExperimentalPluggyClient(transport: $transport))->listTransactions('synthetic', 'a');

        $this->assertFalse($result['ok']);
        $this->assertSame('contract_error', $result['category']);
        $this->assertSame(1, $result['pages_fetched']);
        $this->assertSame(self::NEXT, $result['resume_next']);
        $this->assertSame([self::BASE], $result['transactions']);
        $this->assertCount(2, $transport->recordedRequests());
    }

    public function test_decoder_preserves_each_json_type_and_numeric_literal(): void
    {
        $body = ExperimentalPluggyJsonDecoder::decodeTyped(
            '{"texto":"123","numero":1.2300e+2,"array":[],"objeto":{},"boolean":true,"null":null,"letra":"\u0061"}',
        );

        $this->assertInstanceOf(stdClass::class, $body);
        $this->assertSame('123', $body->texto);
        $this->assertInstanceOf(ExperimentalPluggyJsonNumber::class, $body->numero);
        $this->assertSame('1.2300e+2', $body->numero->literal);
        $this->assertSame([], $body->array);
        $this->assertInstanceOf(stdClass::class, $body->objeto);
        $this->assertTrue($body->boolean);
        $this->assertNull($body->null);
        $this->assertSame('a', $body->letra);
    }

    public static function invalidJsonBoundaries(): array
    {
        $bytes = ExperimentalPluggyJsonDecoder::MAX_BYTES;
        $depth = ExperimentalPluggyJsonDecoder::MAX_DEPTH;

        return [
            'bytes' => ['"'.str_repeat('x', $bytes - 2).'"', '"'.str_repeat('x', $bytes - 1).'"'],
            'profundidade' => [str_repeat('[', $depth).str_repeat(']', $depth), str_repeat('[', $depth + 1).str_repeat(']', $depth + 1)],
            'chave Unicode duplicada' => ['{"b":{"amount":1},"c":{"amount":2}}', '{"amount":1,"\u0061mount":2}'],
        ];
    }

    #[DataProvider('invalidJsonBoundaries')]
    public function test_typed_decoder_preserves_existing_lexer_boundaries(string $valid, string $invalid): void
    {
        $this->assertNotNull(ExperimentalPluggyJsonDecoder::decodeTyped($valid));
        $this->expectException(JsonException::class);

        ExperimentalPluggyJsonDecoder::decodeTyped($invalid);
    }

    public function test_retry_is_not_dispatched_if_sleeper_exhausts_remaining_budget(): void
    {
        $now = 0;
        $transport = $this->transport([MockOnlyPluggyTransport::jsonResponse('{}', 503)]);
        $client = new ExperimentalPluggyClient(
            maxBudgetMs: 1000,
            transport: $transport,
            sleeper: static function () use (&$now): void {
                $now = 1000;
            },
            clock: static function () use (&$now): int {
                return $now;
            },
            jitterProvider: static fn (): int => 0,
        );

        $result = $client->getItem('synthetic', 'item');

        $this->assertFalse($result['ok']);
        $this->assertSame('retry_budget_exceeded', $result['category']);
        $this->assertCount(1, $transport->recordedRequests());
    }

    public static function timings(): array
    {
        return [
            'dentro' => [1000, [[999, 200]], true, 1, []],
            'primeira tardia' => [1000, [[1500, 200]], false, 1, []],
            'fronteira inclusiva de esgotamento' => [1000, [[1000, 200]], false, 1, []],
            'esgotado antes da primeira' => [0, [[0, 200]], false, 0, []],
            'retry dentro' => [1000, [[100, 503], [100, 200]], true, 2, [100]],
            'retry excederia' => [1000, [[950, 503]], false, 1, []],
            'Retry-After excederia' => [1000, [[100, 429, ['Retry-After' => '2']]], false, 1, []],
            'tardia após retry' => [1000, [[100, 503], [801, 200]], false, 2, [100]],
            'fronteira na espera' => [1000, [[900, 503]], false, 1, []],
        ];
    }

    #[DataProvider('timings')]
    public function test_total_budget_is_enforced_on_every_attempt(int $budget, array $steps, bool $ok, int $calls, array $expectedSleeps): void
    {
        $now = 0;
        $sleeps = [];
        $transport = MockOnlyPluggyTransport::fromHandler(function () use (&$steps, &$now): Response {
            [$duration, $status] = $step = array_shift($steps);
            $now += $duration;

            return MockOnlyPluggyTransport::jsonResponse('{}', $status, $step[2] ?? []);
        });
        $client = new ExperimentalPluggyClient(
            maxBudgetMs: $budget,
            transport: $transport,
            sleeper: static function (int $delay) use (&$now, &$sleeps): void {
                $now += $delay;
                $sleeps[] = $delay;
            },
            clock: static function () use (&$now): int {
                return $now;
            },
            jitterProvider: static fn (): int => 0,
        );
        $result = $client->getItem('synthetic', 'item');

        $this->assertSame($ok, $result['ok']);
        $this->assertCount($calls, $transport->recordedRequests());
        $this->assertSame($expectedSleeps, $sleeps);
        if (! $ok) {
            $this->assertSame('retry_budget_exceeded', $result['category']);
        }
    }

    public function test_late_second_page_preserves_cursor_and_previously_accepted_observations(): void
    {
        $now = 0;
        $transport = MockOnlyPluggyTransport::fromHandler(function () use (&$now): Response {
            $now += 600;

            return $now === 600
                ? $this->page([self::BASE], self::NEXT)
                : $this->page([array_replace(self::BASE, ['type' => 'CREDIT'])], 'after=last');
        });
        $client = new ExperimentalPluggyClient(
            maxBudgetMs: 1000,
            transport: $transport,
            clock: static function () use (&$now): int {
                return $now;
            },
        );
        $result = $client->listTransactions('synthetic', 'a');

        $this->assertFalse($result['ok']);
        $this->assertSame('retry_budget_exceeded', $result['category']);
        $this->assertSame(self::NEXT, $result['resume_next']);
        $this->assertSame(1, $result['pages_fetched']);
        $this->assertSame([self::BASE], $result['transactions']);
        $this->assertCount(2, $transport->recordedRequests());
    }

    private function page(array $rows, ?string $next = null): Response
    {
        return MockOnlyPluggyTransport::jsonResponse(['results' => $rows, 'next' => $next]);
    }

    private function transport(array $responses): MockOnlyPluggyTransport
    {
        return MockOnlyPluggyTransport::fromHandler(static function () use (&$responses): Response {
            return array_shift($responses);
        });
    }
}
