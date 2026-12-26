<?php

namespace Tests\Feature;

use Illuminate\Foundation\Testing\DatabaseTransactions;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

/** Recorte por vencimento nas listas de A pagar e A receber (AC-FIN-045). */
class DueDateRangeTest extends TestCase
{
    use DatabaseTransactions;

    public function test_lists_only_what_is_due_in_the_requested_range(): void
    {
        [$user, $pf, $pj] = $this->userWithSpaces();
        Sanctum::actingAs($user);
        foreach (['2026-05-31', '2026-06-01', '2026-06-30', '2026-07-01'] as $due) {
            foreach ([$pf, $pj] as $space) {
                $this->postJson("/api/spaces/{$space->id}/payables", [
                    'kind' => 'single', 'description' => "Conta {$due}", 'amount' => '10.00', 'due_date' => $due,
                ], ['Idempotency-Key' => "range-{$space->id}-{$due}"])->assertCreated();
            }
            $this->postJson("/api/spaces/{$pf->id}/agreements", [
                'description' => "Venda {$due}", 'total' => '10.00', 'installment_count' => 1, 'first_due_date' => $due,
            ], ['Idempotency-Key' => "range-in-{$due}"])->assertSuccessful();
        }
        $base = "/api/spaces/{$pf->id}";
        $june = 'due_from=2026-06-01&due_to=2026-06-30';

        $this->getJson("$base/payables?status=all&$june")->assertOk()
            ->assertJsonPath('data.*.due_date', ['2026-06-01', '2026-06-30']);
        $this->getJson("$base/payables?status=paid&$june")->assertOk()->assertJsonCount(0, 'data');
        $this->getJson("$base/payables?status=all")->assertOk()->assertJsonCount(4, 'data');

        $this->getJson("$base/agreements?status=all&$june")->assertOk()->assertJsonCount(2, 'data');
        $this->getJson("$base/agreements?status=all")->assertOk()->assertJsonCount(4, 'data');

        foreach (['payables', 'agreements'] as $list) {
            $this->getJson("$base/$list?due_from=2026-06-30&due_to=2026-06-01")->assertUnprocessable();
            $this->getJson("$base/$list?due_from=junho")->assertUnprocessable();
        }
    }
}
