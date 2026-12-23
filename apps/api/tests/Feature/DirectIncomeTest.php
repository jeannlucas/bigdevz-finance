<?php

namespace Tests\Feature;

use App\Models\Account;
use App\Models\Agreement;
use App\Models\Receipt;
use App\Models\Space;
use App\Models\User;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Testing\TestResponse;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class DirectIncomeTest extends TestCase
{
    use DatabaseTransactions;

    private User $user;

    private Space $pf;

    private Space $pj;

    private Account $account;

    protected function setUp(): void
    {
        parent::setUp();
        [$this->user, $this->pf, $this->pj] = $this->userWithSpaces();
        Sanctum::actingAs($this->user);
        $this->account = $this->account($this->pf);
    }

    private function account(Space $space): Account
    {
        return $space->accounts()->create([
            'name' => 'Conta teste', 'opening_balance_cents' => 10000, 'opening_balance_date' => '2026-01-01',
        ]);
    }

    /** @param array<string, mixed> $changes */
    private function register(array $changes = [], string $key = 'direct-income-1'): TestResponse
    {
        return $this->postJson("/api/spaces/{$this->pf->id}/agreements/direct-income", [
            'account_id' => $this->account->id,
            'amount' => '250.35',
            'received_on' => '2026-02-15',
            'description' => 'Venda avulsa',
            ...$changes,
        ], ['Idempotency-Key' => $key]);
    }

    public function test_registers_received_income_and_credits_account_once(): void
    {
        $category = $this->pf->categories()->create(['name' => 'Vendas', 'type' => 'income']);

        $this->register(['category_id' => $category->id])->assertCreated()
            ->assertJsonPath('data.description', 'VENDA AVULSA')
            ->assertJsonPath('data.received', '250.35')
            ->assertJsonPath('data.remaining', '0.00')
            ->assertJsonPath('data.first_due_date', '2026-02-15')
            ->assertJsonPath('idempotency.replayed', false);
        $this->register(['category_id' => $category->id])->assertOk()->assertJsonPath('idempotency.replayed', true);
        $this->register(['amount' => '1.00'])->assertConflict();

        $this->assertSame(35035, $this->account->balanceCents());
        $this->assertSame(1, $this->pf->agreements()->count());
        $entries = $this->getJson("/api/spaces/{$this->pf->id}/statement")->assertOk()->json('data');
        $this->assertCount(1, $entries);
        $this->assertSame(['250.35', 'credit', $category->id], [$entries[0]['amount'], $entries[0]['direction'], $entries[0]['category_id']]);
        $this->assertDatabaseHas('obligation_changes', ['space_id' => $this->pf->id, 'subject' => 'receipt', 'action' => 'receive']);
    }

    public function test_reversal_restores_balance_and_leaves_nothing_to_receive(): void
    {
        $this->register()->assertCreated();
        $receipt = Receipt::query()->where('space_id', $this->pf->id)->sole();

        $this->postJson("/api/spaces/{$this->pf->id}/receipts/{$receipt->id}/reversal", ['reason' => 'Engano'], ['Idempotency-Key' => 'rev-1'])->assertCreated();

        $this->assertSame(10000, $this->account->balanceCents());
        $this->assertTrue($this->pf->agreements()->sole()->isCancelled());
        $this->getJson("/api/spaces/{$this->pf->id}/agreements?status=open")->assertOk()->assertJsonCount(0, 'data');
    }

    public function test_correction_keeps_income_active(): void
    {
        $this->register()->assertCreated();
        $receipt = Receipt::query()->where('space_id', $this->pf->id)->sole();

        $this->postJson("/api/spaces/{$this->pf->id}/receipts/{$receipt->id}/correction", [
            'reason' => 'Data errada', 'account_id' => $this->account->id, 'amount' => '250.35', 'received_on' => '2026-02-16',
        ], ['Idempotency-Key' => 'fix-1'])->assertCreated();

        $this->assertSame(35035, $this->account->balanceCents());
        $this->assertFalse($this->pf->agreements()->sole()->isCancelled());
    }

    public function test_rejects_invalid_requests_without_creating_anything(): void
    {
        $tomorrow = now(config('finance.timezone'))->addDay()->toDateString();
        $archived = $this->account($this->pf);
        $archived->forceFill(['archived_at' => now()])->save();

        $this->register(['received_on' => $tomorrow], 'k1')->assertUnprocessable()->assertJsonValidationErrors('received_on');
        $this->register(['received_on' => '2025-12-31'], 'k2')->assertUnprocessable()->assertJsonValidationErrors('received_on');
        $this->register(['amount' => '0.00'], 'k3')->assertUnprocessable()->assertJsonValidationErrors('amount');
        $this->register(['account_id' => $this->account($this->pj)->id], 'k4')->assertUnprocessable()->assertJsonValidationErrors('account_id');
        $this->register(['account_id' => $archived->id], 'k5')->assertUnprocessable()->assertJsonValidationErrors('account_id');
        $expense = $this->pf->categories()->create(['name' => 'Gastos', 'type' => 'expense']);
        $this->register(['category_id' => $expense->id], 'k6')->assertNotFound();

        $this->assertSame(0, Agreement::query()->where('space_id', $this->pf->id)->count());
        $this->assertSame(10000, $this->account->balanceCents());
    }

    public function test_other_user_cannot_register_income_in_the_space(): void
    {
        [$other] = $this->userWithSpaces();
        Sanctum::actingAs($other);

        $this->register()->assertNotFound();
        $this->assertSame(0, $this->pf->agreements()->count());
    }
}
