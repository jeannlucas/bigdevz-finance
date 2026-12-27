<?php

namespace Tests\Feature;

use App\Models\Account;
use App\Models\AccountMovement;
use App\Models\Agreement;
use App\Models\Category;
use App\Models\Installment;
use App\Models\Payable;
use App\Models\Payment;
use App\Models\PluggyAccountLink;
use App\Models\PluggyImportedTransaction;
use App\Models\ReconciledTransaction;
use App\Models\Space;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class PluggyInboxAssistantTest extends TestCase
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
        $this->account = Account::forceCreate([
            'space_id' => $this->space->id, 'name' => 'Conta Teste',
            'opening_balance_cents' => 0, 'opening_balance_date' => now()->toDateString(),
        ]);
        config([
            'pluggy.enabled' => true,
            'pluggy.synthetic_transport' => true,
            'pluggy.manual_sync_cooldown_seconds' => 0,
            'pluggy.allowed_owner_emails' => [strtolower($this->user->email)],
            'pluggy.encryption_key_version' => 1,
            'pluggy.encryption_keys' => [1 => 'synthetic-pluggy-key-v1-for-tests-only-32'],
        ]);
        $this->actingAs($this->user);
    }

    /** @param  array<string, mixed>  $link */
    private function connect(array $link, int $status = 201): int
    {
        $this->postJson('/api/pluggy/connection', [
            'client_id' => 'synthetic-client-id-1234', 'client_secret' => 'synthetic-secret-1234',
        ])->assertCreated();
        $itemId = $this->postJson('/api/pluggy/items', ['pluggy_item_id' => 'item-1'])->assertCreated()->json('item.id');
        $this->postJson("/api/pluggy/items/{$itemId}/links", ['links' => [[
            'pluggy_account_id' => 'syn-mp-checking', 'pluggy_account_name' => 'Conta Corrente', 'pluggy_account_type' => 'BANK',
            'space_id' => $this->space->id, 'account_id' => $this->account->id, ...$link,
        ]]])->assertStatus($status);

        return $itemId;
    }

    private function importNewAccount(int $days = 6): int
    {
        $itemId = $this->connect(['import_from_date' => now()->subDays($days)->toDateString(), 'set_opening_balance' => true]);
        $this->postJson("/api/pluggy/items/{$itemId}/sync")->assertOk();

        return $itemId;
    }

    private function inbox(string $query = 'to_check=1')
    {
        return $this->getJson("/api/spaces/{$this->space->id}/pluggy/inbox?{$query}")->assertOk();
    }

    private function decide(PluggyImportedTransaction $tx, array $body)
    {
        return $this->postJson("/api/spaces/{$this->space->id}/pluggy/inbox/{$tx->id}/reconcile", $body);
    }

    private function tx(string $type): PluggyImportedTransaction
    {
        return PluggyImportedTransaction::where('space_id', $this->space->id)->where('type', $type)->orderByDesc('id')->firstOrFail();
    }

    private function payable(int $cents, string $dueDate, string $description = 'Conta de luz'): Payable
    {
        return Payable::create([
            'space_id' => $this->space->id, 'kind' => 'single', 'description' => $description,
            'amount_cents' => $cents, 'paid_cents' => 0, 'due_date' => $dueDate,
        ]);
    }

    public function test_new_account_opens_with_bank_balance_minus_imported_and_ends_equal(): void
    {
        $from = now()->subDays(6)->toDateString();
        $itemId = $this->importNewAccount();
        $rows = PluggyImportedTransaction::where('space_id', $this->space->id)->get();
        $net = $rows->sum(fn ($tx) => $tx->type === 'credit' ? $tx->amount_cents : -$tx->amount_cents);

        $this->assertGreaterThan(0, $rows->count());
        $this->assertGreaterThanOrEqual($from, $rows->min('posted_at')->toDateString());
        $this->account->refresh();
        $this->assertSame(452075 - $net, $this->account->opening_balance_cents);
        $this->assertSame($from, $this->account->opening_balance_date->toDateString());
        $this->assertFalse(PluggyAccountLink::where('account_id', $this->account->id)->firstOrFail()->set_opening_balance);

        foreach ($rows as $tx) {
            $this->decide($tx, ['action' => 'create_movement'])->assertOk();
        }
        $this->assertSame(452075, $this->account->refresh()->balanceCents());
        $this->inbox()->assertJsonPath('summary.to_check_count', 0)
            ->assertJsonPath('balances.0.bank_cents', 452075)
            ->assertJsonPath('balances.0.finance_cents', 452075);

        // Nova sincronização não repete nem mexe outra vez no saldo inicial.
        $this->postJson("/api/pluggy/items/{$itemId}/sync")->assertOk()->assertJsonPath('sync_log.transactions_imported', 0);
        $this->assertSame(1, $this->account->openingAdjustments()->count());
    }

    public function test_existing_account_keeps_opening_and_never_imports_before_it(): void
    {
        $opened = now()->subDays(3)->toDateString();
        $this->account->forceFill(['opening_balance_cents' => 12345, 'opening_balance_date' => $opened])->save();
        $itemId = $this->connect(['import_from_date' => now()->subDays(20)->toDateString()]);
        $this->postJson("/api/pluggy/items/{$itemId}/sync")->assertOk();

        $this->assertSame(12345, $this->account->refresh()->opening_balance_cents);
        $this->assertSame($opened, PluggyImportedTransaction::where('space_id', $this->space->id)->min('posted_at'));
    }

    public function test_opening_from_bank_is_refused_when_account_has_movements(): void
    {
        $this->movement(-1000, now()->toDateString());
        $this->connect(['set_opening_balance' => true], 422);
    }

    public function test_suggests_each_payable_once_and_settles_it(): void
    {
        $this->importNewAccount();
        $payable = $this->payable(4550, now()->toDateString());

        $rows = collect($this->inbox()->json('data'))->whereNotNull('suggestion');
        $this->assertCount(1, $rows);
        $this->assertSame('payable', $rows->first()['suggestion']['type']);
        $this->assertSame($payable->id, $rows->first()['suggestion']['id']);

        $tx = PluggyImportedTransaction::findOrFail($rows->first()['id']);
        $this->decide($tx, ['action' => 'settle_payable', 'payable_id' => $payable->id])->assertOk();
        $this->assertSame(4550, $payable->refresh()->paid_cents);
        $reconciled = ReconciledTransaction::findOrFail($tx->refresh()->reconciled_transaction_id);
        $this->assertSame(['payable', $payable->id], [$reconciled->matched_type, $reconciled->matched_id]);
        $this->assertSame(-4550, AccountMovement::findOrFail($reconciled->account_movement_id)->amount_cents);
    }

    public function test_receives_installment_from_bank_credit(): void
    {
        $this->importNewAccount();
        $this->postJson("/api/spaces/{$this->space->id}/agreements", [
            'description' => 'Projeto', 'installments' => [['amount' => '250.00', 'due_date' => now()->toDateString()]],
        ]);
        $installment = Installment::where('space_id', $this->space->id)->first();
        if ($installment === null) {
            $agreement = Agreement::forceCreate(['space_id' => $this->space->id, 'description' => 'Projeto', 'total_cents' => 25000]);
            $installment = Installment::forceCreate([
                'space_id' => $this->space->id, 'agreement_id' => $agreement->id, 'number' => 1,
                'amount_cents' => 25000, 'due_date' => now()->toDateString(),
            ]);
        }

        $row = collect($this->inbox()->json('data'))->firstWhere('suggestion.type', 'installment');
        $this->assertSame($installment->id, $row['suggestion']['id']);
        $this->decide(PluggyImportedTransaction::findOrFail($row['id']), [
            'action' => 'settle_installment', 'installment_id' => $installment->id,
        ])->assertOk();
        $this->assertSame(0, $installment->refresh()->remainingCents());
    }

    public function test_possible_duplicate_comes_before_payable_and_is_used_once(): void
    {
        $this->importNewAccount();
        $this->payable(4550, now()->toDateString());
        $movement = $this->movement(-4550, now()->toDateString());

        $types = collect($this->inbox()->json('data'))->pluck('suggestion')->filter()->countBy('type');
        $this->assertSame(['movement' => 1, 'payable' => 1], $types->sortKeys()->all());

        $row = collect($this->inbox()->json('data'))->firstWhere('suggestion.type', 'movement');
        $this->decide(PluggyImportedTransaction::findOrFail($row['id']), [
            'action' => 'link_movement', 'account_movement_id' => $movement->id,
        ])->assertOk();
        $this->assertNull(collect($this->inbox()->json('data'))->firstWhere('suggestion.type', 'movement'));
        $this->assertSame(1, AccountMovement::where('account_id', $this->account->id)->count());
    }

    public function test_new_expense_keeps_chosen_name_and_category(): void
    {
        $this->importNewAccount();
        $category = $this->category('expense');
        $income = $this->category('income');
        $tx = $this->tx('debit');

        $this->decide($tx, ['action' => 'create_movement', 'category_id' => $income->id])->assertStatus(422);
        $this->decide($tx, ['action' => 'create_movement', 'counterparty_name' => 'Loja Exemplo', 'category_id' => $category->id])->assertOk();

        $payable = Payable::where('space_id', $this->space->id)->sole();
        $this->assertSame('LOJA EXEMPLO', $payable->payee);
        $this->assertSame($category->id, $payable->category_id);
    }

    public function test_targets_from_another_space_or_wrong_direction_are_refused(): void
    {
        $this->importNewAccount();
        $other = Space::where('user_id', $this->user->id)->where('id', '!=', $this->space->id)->firstOrFail();
        $foreign = $this->payable(4550, now()->toDateString());
        $foreign->forceFill(['space_id' => $other->id])->save();
        $own = $this->payable(25000, now()->toDateString());

        $this->decide($this->tx('debit'), ['action' => 'settle_payable', 'payable_id' => $foreign->id])->assertStatus(422);
        $this->decide($this->tx('credit'), ['action' => 'settle_payable', 'payable_id' => $own->id])->assertStatus(422);
        $this->assertSame(0, AccountMovement::where('account_id', $this->account->id)->count());
    }

    public function test_each_bank_shows_its_own_queue(): void
    {
        $this->importNewAccount();
        $total = PluggyImportedTransaction::where('space_id', $this->space->id)->toCheck()->count();
        $other = Account::forceCreate([
            'space_id' => $this->space->id, 'name' => 'Outro Banco',
            'opening_balance_cents' => 0, 'opening_balance_date' => now()->subDays(30)->toDateString(),
        ]);
        $moved = PluggyImportedTransaction::where('space_id', $this->space->id)->toCheck()->firstOrFail();
        $moved->update(['account_id' => $other->id]);

        $this->inbox()->assertJsonPath('meta.total', $total)
            ->assertJsonPath('balances.0.to_check_count', $total - 1)
            ->assertJsonPath('balances.1.account_id', $other->id)
            ->assertJsonPath('balances.1.to_check_count', 1)
            ->assertJsonPath('balances.1.bank_cents', null);

        // Escolher um banco filtra a fila, mas os demais seguem disponíveis.
        $this->inbox("to_check=1&account_id={$other->id}")
            ->assertJsonPath('meta.total', 1)
            ->assertJsonPath('data.0.id', $moved->id)
            ->assertJsonCount(2, 'balances');
    }

    public function test_options_list_open_bills_that_fit_and_summary_counts_the_queue(): void
    {
        $this->importNewAccount();
        $near = $this->payable(4550, now()->toDateString(), 'Perto');
        $far = $this->payable(9000, now()->addMonths(2)->toDateString(), 'Longe');
        $this->payable(100, now()->toDateString(), 'Menor que o movimento');
        $tx = $this->tx('debit');

        $this->getJson("/api/spaces/{$this->space->id}/pluggy/inbox/{$tx->id}/options")->assertOk()
            ->assertJsonPath('data.*.id', [$near->id, $far->id]);
        $waiting = $this->inbox()->json('summary.to_check_count');
        $this->assertGreaterThan(0, $waiting);
        $this->getJson("/api/spaces/{$this->space->id}/summary")->assertOk()->assertJsonPath('data.bank_to_check_count', $waiting);
    }

    public function test_payer_and_receiver_names_follow_the_direction(): void
    {
        $tx = new PluggyImportedTransaction(['type' => 'credit', 'metadata_json' => [
            'paymentData' => ['paymentMethod' => 'pix', 'payer' => ['name' => ' Quem Pagou '], 'receiver' => ['name' => 'Quem Recebeu']],
        ]]);
        $this->assertSame('Quem Pagou', $tx->counterpartyName());
        $this->assertSame('PIX', $tx->paymentMethod());
        $tx->type = 'debit';
        $this->assertSame('Quem Recebeu', $tx->counterpartyName());
        $tx->metadata_json = null;
        $this->assertNull($tx->counterpartyName());
    }

    private function category(string $type): Category
    {
        return Category::forceCreate([
            'space_id' => $this->space->id, 'name' => "TESTE {$type}", 'type' => $type, 'icon' => 'category', 'color' => '#1E5BB8',
        ]);
    }

    private function movement(int $cents, string $date): AccountMovement
    {
        $payable = $this->payable(abs($cents), $date, 'Lançado à mão');
        $payable->forceFill(['paid_cents' => abs($cents)])->save();
        $payment = Payment::create([
            'space_id' => $this->space->id, 'payable_id' => $payable->id, 'account_id' => $this->account->id,
            'user_id' => $this->user->id, 'amount_cents' => abs($cents), 'principal_cents' => abs($cents),
            'interest_cents' => 0, 'fine_cents' => 0, 'discount_cents' => 0, 'total_cents' => abs($cents), 'paid_on' => $date,
        ]);

        return AccountMovement::forceCreate([
            'account_id' => $this->account->id, 'amount_cents' => $cents, 'effective_date' => $date, 'payment_id' => $payment->id,
        ]);
    }
}
