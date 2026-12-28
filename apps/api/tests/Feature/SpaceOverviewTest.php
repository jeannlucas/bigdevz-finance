<?php

namespace Tests\Feature;

use App\Models\Account;
use App\Models\Space;
use App\Models\User;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Support\Carbon;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

/** Previsão diária, resultado mensal e categorias do mês exibidos no Início (AC-FIN-042 a 044). */
class SpaceOverviewTest extends TestCase
{
    use DatabaseTransactions;

    private User $user;

    private Space $pf;

    private Space $pj;

    private Account $bank;

    private Account $wallet;

    private int $keys = 0;

    protected function setUp(): void
    {
        parent::setUp();
        $this->travelTo(Carbon::parse('2026-06-15 12:00:00', config('finance.timezone')));
        [$this->user, $this->pf, $this->pj] = $this->userWithSpaces();
        Sanctum::actingAs($this->user);
        $this->bank = $this->account($this->pf, 'Banco', 100000);
        $this->wallet = $this->account($this->pf, 'Carteira', 50000);
    }

    private function account(Space $space, string $name, int $cents, string $opened = '2026-01-01'): Account
    {
        return $space->accounts()->create(['name' => $name, 'opening_balance_cents' => $cents, 'opening_balance_date' => $opened]);
    }

    private function send(string $path, array $data, ?Space $space = null): array
    {
        return $this->postJson('/api/spaces/'.($space ?? $this->pf)->id.$path, $data, ['Idempotency-Key' => 'overview-'.++$this->keys])
            ->assertSuccessful()->json('data') ?? [];
    }

    private function spend(string $amount, string $date, ?int $category = null): void
    {
        $this->send('/payables/direct-expense', [
            'account_id' => $this->bank->id, 'amount' => $amount, 'paid_on' => $date,
            'description' => 'Mercado', 'category_id' => $category,
        ]);
    }

    private function earn(string $amount, string $date): void
    {
        $this->send('/agreements/direct-income', [
            'account_id' => $this->bank->id, 'amount' => $amount, 'received_on' => $date, 'description' => 'Venda',
        ]);
    }

    private function transfer(array $data): array
    {
        return $this->send('/transfers', ['source_account_id' => $this->bank->id, 'transferred_at' => '2026-06-10', ...$data]);
    }

    private function summary(): array
    {
        return $this->getJson("/api/spaces/{$this->pf->id}/summary")->assertOk()->json('data');
    }

    public function test_projection_follows_daily_due_dates_until_thirty_days(): void
    {
        foreach ([['2026-06-14', '9.00'], ['2026-06-15', '100.00'], ['2026-06-20', '1600.00'], ['2026-07-15', '50.00'], ['2026-07-16', '7.00']] as [$date, $amount]) {
            $this->send('/payables', ['kind' => 'single', 'description' => 'Conta', 'amount' => $amount, 'due_date' => $date]);
        }
        $this->pf->agreements()->create(['description' => 'Venda', 'total_cents' => 30000, 'installment_count' => 1, 'first_due_date' => '2026-06-25'])
            ->installments()->create(['space_id' => $this->pf->id, 'number' => 1, 'amount_cents' => 30000, 'received_cents' => 0, 'due_date' => '2026-06-25']);

        $data = $this->summary();
        $points = collect($data['projection'])->pluck('balance', 'date');

        $this->assertCount(31, $points);
        $this->assertSame('1400.00', $points['2026-06-15']);
        $this->assertSame('-200.00', $points['2026-06-20']);
        $this->assertSame('100.00', $points['2026-06-25']);
        $this->assertSame('50.00', $points['2026-07-15']);
        $this->assertSame('1500.00', $data['balance']);
    }

    public function test_monthly_result_ignores_own_transfers_and_nets_reversals(): void
    {
        $company = $this->account($this->pj, 'Empresa', 0);
        $this->earn('500.00', '2026-06-02');
        $this->spend('120.00', '2026-06-03');
        $this->spend('80.00', '2026-05-20');
        $this->transfer(['destination_account_id' => $this->wallet->id, 'amount' => '300.00']);
        $this->transfer(['destination_space_id' => $this->pj->id, 'destination_account_id' => $company->id, 'amount' => '40.00']);
        // Estornar devolve o valor às saídas, em vez de contar como entrada.
        $this->spend('30.00', '2026-06-04');
        $payment = $this->pf->payables()->latest('id')->first()->payments()->first();
        $this->send("/payments/{$payment->id}/reversal", ['reason' => 'Lançado em dobro']);

        $months = $this->summary()['monthly'];

        $this->assertSame(['2026-01', '2026-02', '2026-03', '2026-04', '2026-05', '2026-06'], array_column($months, 'month'));
        $this->assertSame(['month' => '2026-05', 'inflow' => '0.00', 'outflow' => '80.00', 'net' => '-80.00'], $months[4]);
        $this->assertSame(['month' => '2026-06', 'inflow' => '500.00', 'outflow' => '160.00', 'net' => '340.00'], $months[5]);

        // O extrato usa a mesma regra.
        $entries = collect($this->getJson("/api/spaces/{$this->pf->id}/statement?from=2026-06-01&to=2026-06-30")->assertOk()->json('data'));
        $this->assertSame(50000, $entries->where('flow', 'in')->sum('raw_amount_cents'));
        $this->assertSame(-16000, $entries->where('flow', 'out')->sum('raw_amount_cents'));
        $this->assertCount(2, $entries->where('flow', 'internal'));
    }

    public function test_month_categories_sum_what_was_actually_paid_this_month(): void
    {
        $home = $this->pf->categories()->create(['name' => 'Casa', 'type' => 'expense']);
        $power = $this->pf->categories()->create(['name' => 'Energia', 'type' => 'expense', 'parent_id' => $home->id]);
        $this->spend('30.00', '2026-06-03', $home->id);
        $this->spend('50.00', '2026-06-04', $power->id);
        $this->spend('70.00', '2026-05-04', $power->id);
        $this->send('/payables', ['kind' => 'single', 'description' => 'Futura', 'amount' => '900.00', 'due_date' => '2026-06-28', 'category_id' => $home->id]);

        $data = $this->summary();
        $expenses = $data['month_categories_summary']['expenses'];

        $this->assertCount(1, $expenses);
        $this->assertSame([$home->id, '80.00', 2], [$expenses[0]['id'], $expenses[0]['total'], count($expenses[0]['composition'])]);
        $this->assertSame('80.00', $data['monthly'][5]['outflow']);
    }

    public function test_statement_identifies_the_origin_of_each_entry(): void
    {
        $this->spend('12.00', '2026-06-03');
        $this->earn('15.00', '2026-06-04');
        $this->transfer(['destination_account_id' => $this->wallet->id, 'amount' => '20.00']);

        $entries = collect($this->getJson("/api/spaces/{$this->pf->id}/statement?from=2026-06-01")->assertOk()->json('data'))->groupBy('type');

        $this->assertSame('MERCADO', $entries['payment'][0]['name']);
        $this->assertSame($this->pf->payables()->first()->id, $entries['payment'][0]['payable_id']);
        $this->assertSame('VENDA', $entries['receipt'][0]['name']);
        $this->assertSame($this->pf->agreements()->first()->id, $entries['receipt'][0]['agreement_id']);
        $this->assertNotNull($entries['receipt'][0]['installment_id']);
        $this->assertCount(1, $entries['transfer']->pluck('transfer_id')->unique());
        $this->assertEqualsCanonicalizing([$this->bank->name, $this->wallet->name], $entries['transfer']->pluck('counterpart_name')->all());
    }

    public function test_category_filter_includes_the_reversal_of_the_payment(): void
    {
        $home = $this->pf->categories()->create(['name' => 'Casa', 'type' => 'expense']);
        $this->spend('30.00', '2026-06-04', $home->id);
        $payment = $this->pf->payables()->first()->payments()->first();
        $this->send("/payments/{$payment->id}/reversal", ['reason' => 'Lançado em dobro']);

        $entries = collect($this->getJson("/api/spaces/{$this->pf->id}/statement?category_id={$home->id}")->assertOk()->json('data'));

        $this->assertEqualsCanonicalizing(['payment', 'payment_reversal'], $entries->pluck('type')->all());
        $this->assertSame(0, $entries->sum('raw_amount_cents'));
    }

    public function test_accounts_show_month_change_and_last_movement(): void
    {
        $this->earn('500.00', '2026-05-30');
        $this->spend('120.00', '2026-06-03');
        $this->transfer(['destination_account_id' => $this->wallet->id, 'amount' => '20.00']);

        $accounts = collect($this->getJson("/api/spaces/{$this->pf->id}/accounts")->assertOk()->json('data'))->keyBy('id');

        $this->assertSame(['-140.00', '2026-06-10'], [$accounts[$this->bank->id]['month_change'], $accounts[$this->bank->id]['last_movement_date']]);
        $this->assertSame('20.00', $accounts[$this->wallet->id]['month_change']);
    }

    public function test_cash_flow_counts_what_is_still_due_today_and_accounts_opened_today(): void
    {
        $this->account($this->pf, 'Nova', 7000, '2026-06-15');
        $this->send('/payables', ['kind' => 'single', 'description' => 'Luz', 'amount' => '189.90', 'due_date' => '2026-06-15']);

        $flow = $this->getJson("/api/spaces/{$this->pf->id}/cash-flow?days=30&view=cash")->assertOk()->json('data');

        $this->assertSame(157000, $flow['initial_balance_cents']);
        $this->assertSame(138010, $flow['daily'][0]['projected_balance_cents']);
        $this->assertSame(138010, $flow['summary']['final_projected_balance_cents']);
    }
}
