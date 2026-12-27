<?php

namespace Tests\Feature;

use App\Models\Account;
use App\Models\AccountMovement;
use App\Models\Payable;
use App\Models\Payment;
use App\Models\PluggyImportedTransaction;
use App\Models\ReconciledTransaction;
use App\Models\Space;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class PluggyInboxReconcileTest extends TestCase
{
    use RefreshDatabase;

    private User $user;

    private Space $space;

    private Account $account;

    protected function setUp(): void
    {
        parent::setUp();
        $this->user = User::factory()->create();
        $this->space = Space::where('user_id', $this->user->id)->where('kind', 'PF')->firstOrFail();
        $this->account = $this->account('Conta Teste');
        config([
            'pluggy.enabled' => true,
            'pluggy.synthetic_transport' => true,
            'pluggy.manual_sync_cooldown_seconds' => 0,
            'pluggy.allowed_owner_emails' => [strtolower($this->user->email)],
            'pluggy.encryption_key_version' => 1,
            'pluggy.encryption_keys' => [1 => 'synthetic-pluggy-key-v1-for-tests-only-32'],
        ]);
    }

    private function account(string $name, string $openedOn = '2020-01-01'): Account
    {
        return Account::forceCreate([
            'space_id' => $this->space->id,
            'name' => $name,
            'opening_balance_cents' => 100000,
            'opening_balance_date' => $openedOn,
        ]);
    }

    /** Conecta, vincula e importa pelo transporte simulado, como o app faz. */
    private function import(): void
    {
        $this->actingAs($this->user);
        $this->postJson('/api/pluggy/connection', [
            'client_id' => 'synthetic-client-id-1234',
            'client_secret' => 'synthetic-secret-1234',
        ])->assertCreated();
        $itemId = $this->postJson('/api/pluggy/items', ['pluggy_item_id' => 'item-1'])->assertCreated()->json('item.id');
        $this->postJson("/api/pluggy/items/{$itemId}/links", ['links' => [[
            'pluggy_account_id' => 'syn-mp-checking',
            'pluggy_account_name' => 'Conta Corrente',
            'pluggy_account_type' => 'BANK',
            'space_id' => $this->space->id,
            'account_id' => $this->account->id,
            'import_from_date' => now()->subDays(60)->toDateString(),
        ]]])->assertCreated();
        $this->postJson("/api/pluggy/items/{$itemId}/sync")->assertOk()
            ->assertJsonPath('sync_log.transactions_imported', 460);
    }

    private function url(PluggyImportedTransaction $transaction): string
    {
        return "/api/spaces/{$this->space->id}/pluggy/inbox/{$transaction->id}/reconcile";
    }

    public function test_create_movement_posts_credit_and_debit_once(): void
    {
        $this->import();
        $balance = $this->account->balanceCents();

        foreach (['credit' => 25000, 'debit' => -4550] as $type => $cents) {
            $transaction = PluggyImportedTransaction::where('type', $type)->firstOrFail();
            $this->postJson($this->url($transaction), ['action' => 'create_movement'])->assertOk();

            $reconciled = ReconciledTransaction::findOrFail($transaction->refresh()->reconciled_transaction_id);
            $movement = AccountMovement::findOrFail($reconciled->account_movement_id);
            $this->assertSame('reconciled', $transaction->inbox_status);
            $this->assertSame('pluggy', $reconciled->source);
            $this->assertSame($transaction->external_identity_id, $reconciled->external_identity_id);
            $this->assertSame($transaction->description, $reconciled->memo);
            $this->assertSame($cents, $movement->amount_cents);
            $this->assertSame($this->account->id, $movement->account_id);

            $this->postJson($this->url($transaction), ['action' => 'create_movement'])->assertStatus(422);
        }

        $this->assertSame($balance + 25000 - 4550, $this->account->refresh()->balanceCents());
        $this->assertSame(2, AccountMovement::where('account_id', $this->account->id)->count());
    }

    public function test_rejected_movement_keeps_transaction_pending_and_can_be_retried(): void
    {
        $this->import();
        $transaction = PluggyImportedTransaction::where('type', 'debit')->firstOrFail();
        $this->account->forceFill(['opening_balance_date' => now()->addDay()->toDateString()])->save();

        $this->postJson($this->url($transaction), ['action' => 'create_movement'])->assertStatus(422);
        $this->assertSame('pending', $transaction->refresh()->inbox_status);
        $this->assertSame(0, AccountMovement::where('account_id', $this->account->id)->count());

        $this->account->forceFill(['opening_balance_date' => '2020-01-01'])->save();
        $this->postJson($this->url($transaction), ['action' => 'create_movement'])->assertOk();
    }

    public function test_link_movement_requires_same_account_same_amount_and_unlinked(): void
    {
        $this->import();
        [$first, $second] = PluggyImportedTransaction::where('type', 'debit')->limit(2)->get();
        $other = $this->account('Outra Conta');
        $make = fn (Account $account, int $cents) => AccountMovement::forceCreate([
            'account_id' => $account->id, 'amount_cents' => $cents, 'effective_date' => now()->toDateString(),
            'payment_id' => $this->payment($account, abs($cents)),
        ]);
        $link = fn (PluggyImportedTransaction $tx, AccountMovement $movement) => $this->postJson($this->url($tx), [
            'action' => 'link_movement', 'account_movement_id' => $movement->id,
        ]);

        $link($first, $make($other, -4550))->assertStatus(422);
        $link($first, $make($this->account, -9999))->assertStatus(422);
        $valid = $make($this->account, -4550);
        $link($first, $valid)->assertOk()->assertJsonPath('reconciled_transaction.account_movement_id', $valid->id);
        $link($second, $valid)->assertStatus(422);
    }

    public function test_card_transaction_is_refused_without_side_effects(): void
    {
        $this->import();
        $transaction = PluggyImportedTransaction::where('type', 'debit')->firstOrFail();
        $transaction->forceFill(['account_id' => null])->save();

        $this->postJson($this->url($transaction), ['action' => 'create_movement'])->assertStatus(422);
        $this->assertSame('pending', $transaction->refresh()->inbox_status);
        $this->assertSame(0, ReconciledTransaction::where('space_id', $this->space->id)->count());
    }

    private function payment(Account $account, int $cents): int
    {
        $payable = Payable::create([
            'space_id' => $this->space->id, 'kind' => 'single', 'description' => 'Teste',
            'amount_cents' => $cents, 'paid_cents' => $cents, 'due_date' => now()->toDateString(),
        ]);

        return Payment::create([
            'space_id' => $this->space->id, 'payable_id' => $payable->id, 'account_id' => $account->id,
            'user_id' => $this->user->id, 'amount_cents' => $cents, 'principal_cents' => $cents,
            'interest_cents' => 0, 'fine_cents' => 0, 'discount_cents' => 0, 'total_cents' => $cents,
            'paid_on' => now()->toDateString(),
        ])->id;
    }
}
