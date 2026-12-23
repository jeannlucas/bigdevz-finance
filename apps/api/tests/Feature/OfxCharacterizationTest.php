<?php

namespace Tests\Feature;

use App\Models\Category;
use App\Models\Installment;
use App\Models\Payable;
use App\Models\ReconciledTransaction;
use App\Models\Space;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class OfxCharacterizationTest extends TestCase
{
    use RefreshDatabase;

    private function createContext(): array
    {
        $user = User::factory()->create(['name' => 'Owner User']);
        $space = $user->spaces()->where('kind', Space::PJ)->firstOrFail();

        $account = $space->accounts()->create([
            'name' => 'Conta Principal',
            'opening_balance_cents' => 100000,
            'opening_balance_date' => '2026-01-01',
        ]);

        return [$user, $space, $account];
    }

    public function test_parse_suggestions_respect_amount_remaining_and_seven_day_tolerance(): void
    {
        [$user, $space, $account] = $this->createContext();

        // Payable parcial: total 200.00, pago 50.00 -> restante 150.00 (15000 cents)
        $payableMatch = Payable::create([
            'space_id' => $space->id,
            'kind' => 'single',
            'description' => 'Fornecedor Parcial',
            'amount_cents' => 20000,
            'paid_cents' => 5000,
            'due_date' => '2026-11-17', // +7 dias de 2026-11-10
        ]);

        // Payable fora da tolerância (+8 dias)
        Payable::create([
            'space_id' => $space->id,
            'kind' => 'single',
            'description' => 'Fornecedor Fora Tolerancia',
            'amount_cents' => 9900,
            'paid_cents' => 0,
            'due_date' => '2026-11-18',
        ]);

        // Installment parcial: total 300.00, recebido 100.00 -> restante 200.00 (20000 cents)
        $agreement = $space->agreements()->create([
            'description' => 'Cliente Acordo',
            'payer' => 'Cliente X',
            'total_cents' => 30000,
            'installment_count' => 1,
            'first_due_date' => '2026-11-03',
        ]);
        $installmentMatch = $agreement->installments()->create([
            'space_id' => $space->id,
            'number' => 1,
            'amount_cents' => 30000,
            'received_cents' => 10000,
            'due_date' => '2026-11-03', // -7 dias de 2026-11-10
        ]);

        $ofx = <<<'OFX'
<OFX><BANKMSGSRSV1><STMTTRNRS><STMTRS><BANKTRANLIST>
<STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20261110<TRNAMT>-150.00<FITID>CHAR-P1<MEMO>Debito 150</STMTTRN>
<STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20261110<TRNAMT>-99.00<FITID>CHAR-P2<MEMO>Debito fora 7d</STMTTRN>
<STMTTRN><TRNTYPE>CREDIT<DTPOSTED>20261110<TRNAMT>200.00<FITID>CHAR-R1<MEMO>Credito 200</STMTTRN>
<STMTTRN><TRNTYPE>CREDIT<DTPOSTED>20261110<TRNAMT>77.77<FITID>CHAR-NONE<MEMO>Sem match</STMTTRN>
</BANKTRANLIST></STMTRS></STMTTRNRS></BANKMSGSRSV1></OFX>
OFX;

        $response = $this->actingAs($user)
            ->postJson("/api/spaces/{$space->id}/ofx/parse", [
                'account_id' => $account->id,
                'ofx_content' => $ofx,
            ])
            ->assertOk();

        $txs = collect($response->json('data.transactions'))->keyBy('fitid');

        $this->assertSame('payable', $txs['CHAR-P1']['suggested_match']['type']);
        $this->assertSame($payableMatch->id, $txs['CHAR-P1']['suggested_match']['id']);
        $this->assertSame('150.00', $txs['CHAR-P1']['suggested_match']['amount']);

        $this->assertNull($txs['CHAR-P2']['suggested_match']);

        $this->assertSame('installment', $txs['CHAR-R1']['suggested_match']['type']);
        $this->assertSame($installmentMatch->id, $txs['CHAR-R1']['suggested_match']['id']);
        $this->assertSame('200.00', $txs['CHAR-R1']['suggested_match']['amount']);

        $this->assertNull($txs['CHAR-NONE']['suggested_match']);
    }

    public function test_reconcile_supports_all_actions_and_updates_balances_and_history(): void
    {
        [$user, $space, $account] = $this->createContext();
        $category = Category::create([
            'space_id' => $space->id,
            'name' => 'Serviços',
            'type' => 'expense',
        ]);

        $payable = Payable::create([
            'space_id' => $space->id,
            'kind' => 'single',
            'description' => 'Conta Integral',
            'amount_cents' => 25000,
            'due_date' => '2026-11-10',
        ]);

        $agreement = $space->agreements()->create([
            'description' => 'Recebimento Integral',
            'payer' => 'Cliente Y',
            'total_cents' => 40000,
            'installment_count' => 1,
            'first_due_date' => '2026-11-10',
        ]);
        $installment = $agreement->installments()->create([
            'space_id' => $space->id,
            'number' => 1,
            'amount_cents' => 40000,
            'due_date' => '2026-11-10',
        ]);

        $response = $this->actingAs($user)
            ->postJson("/api/spaces/{$space->id}/ofx/reconcile", [
                'account_id' => $account->id,
                'transactions' => [
                    [
                        'fitid' => 'ACT-PAY',
                        'action' => 'match_payable',
                        'amount_cents' => 25000,
                        'posted_at' => '2026-11-10',
                        'memo' => 'Pgto conta',
                        'payable_id' => $payable->id,
                    ],
                    [
                        'fitid' => 'ACT-REC',
                        'action' => 'match_installment',
                        'amount_cents' => 40000,
                        'posted_at' => '2026-11-10',
                        'memo' => 'Recto parcela',
                        'installment_id' => $installment->id,
                    ],
                    [
                        'fitid' => 'ACT-NEW-DEB',
                        'action' => 'new_movement',
                        'type' => 'debit',
                        'amount_cents' => 5000,
                        'posted_at' => '2026-11-10',
                        'memo' => 'Tarifa Bancária',
                        'category_id' => $category->id,
                    ],
                    [
                        'fitid' => 'ACT-IGN',
                        'action' => 'ignore',
                        'amount_cents' => 1234,
                        'posted_at' => '2026-11-10',
                        'memo' => 'Ignorada',
                    ],
                ],
            ])
            ->assertOk();

        $this->assertSame(3, $response->json('data.reconciled_count'));
        $this->assertSame(1, $response->json('data.ignored_count'));

        $this->assertSame(110000, $account->fresh()->balanceCents());

        $this->assertDatabaseHas('reconciled_transactions', [
            'account_id' => $account->id,
            'fitid' => 'ACT-IGN',
            'matched_type' => 'ignored',
        ]);
        $this->assertDatabaseHas('reconciled_transactions', [
            'account_id' => $account->id,
            'fitid' => 'ACT-NEW-DEB',
            'matched_type' => 'new_movement_payable',
        ]);
    }

    public function test_same_fitid_is_allowed_across_different_accounts_and_spaces_but_not_same_account(): void
    {
        [$user, $space, $accountA] = $this->createContext();
        $accountB = $space->accounts()->create([
            'name' => 'Conta Secundária',
            'opening_balance_cents' => 0,
            'opening_balance_date' => '2026-01-01',
        ]);

        $payload = [
            'transactions' => [
                [
                    'fitid' => 'SHARED-FITID',
                    'action' => 'ignore',
                    'amount_cents' => 1000,
                    'posted_at' => '2026-11-10',
                    'memo' => 'Teste',
                ],
            ],
        ];

        $this->actingAs($user)
            ->postJson("/api/spaces/{$space->id}/ofx/reconcile", array_merge($payload, ['account_id' => $accountA->id]))
            ->assertOk()
            ->assertJsonPath('data.ignored_count', 1);

        // Repetição na mesma conta é ignorada
        $this->actingAs($user)
            ->postJson("/api/spaces/{$space->id}/ofx/reconcile", array_merge($payload, ['account_id' => $accountA->id]))
            ->assertOk()
            ->assertJsonPath('data.ignored_count', 0);

        // Mesma FITID em outra conta é permitida
        $this->actingAs($user)
            ->postJson("/api/spaces/{$space->id}/ofx/reconcile", array_merge($payload, ['account_id' => $accountB->id]))
            ->assertOk()
            ->assertJsonPath('data.ignored_count', 1);
    }

    public function test_reconcile_rolls_back_entire_batch_on_intermediate_failure_and_blocks_idor(): void
    {
        [$user, $space, $account] = $this->createContext();

        $otherUser = User::factory()->create(['name' => 'Other']);
        $otherSpace = $otherUser->spaces()->where('kind', Space::PJ)->firstOrFail();
        $otherPayable = Payable::create([
            'space_id' => $otherSpace->id,
            'kind' => 'single',
            'description' => 'Payable Alheio',
            'amount_cents' => 5000,
            'due_date' => '2026-11-10',
        ]);

        // Primeiro item válido (ignore), segundo item IDOR (payable de outro espaço) -> 404 e rollback total
        $this->actingAs($user)
            ->postJson("/api/spaces/{$space->id}/ofx/reconcile", [
                'account_id' => $account->id,
                'transactions' => [
                    [
                        'fitid' => 'ROLLBACK-1',
                        'action' => 'ignore',
                        'amount_cents' => 1000,
                        'posted_at' => '2026-11-10',
                    ],
                    [
                        'fitid' => 'ROLLBACK-2',
                        'action' => 'match_payable',
                        'amount_cents' => 5000,
                        'posted_at' => '2026-11-10',
                        'payable_id' => $otherPayable->id,
                    ],
                ],
            ])
            ->assertNotFound();

        $this->assertSame(0, ReconciledTransaction::query()->where('account_id', $account->id)->count());
    }
}
