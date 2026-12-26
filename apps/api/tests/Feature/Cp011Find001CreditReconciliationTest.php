<?php

namespace Tests\Feature;

use App\Models\AccountMovement;
use App\Models\Agreement;
use App\Models\Category;
use App\Models\Installment;
use App\Models\Payable;
use App\Models\Receipt;
use App\Models\ReconciledTransaction;
use App\Models\Space;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class Cp011Find001CreditReconciliationTest extends TestCase
{
    use RefreshDatabase;

    private function createContext(): array
    {
        $user = User::factory()->create(['name' => 'Owner User']);
        $space = $user->spaces()->where('kind', Space::PJ)->firstOrFail();

        $account = $space->accounts()->create([
            'name' => 'Conta Principal',
            'opening_balance_cents' => 10000, // R$ 100,00
            'opening_balance_date' => '2026-01-01',
        ]);

        $category = Category::create([
            'space_id' => $space->id,
            'name' => 'Receitas Avulsas',
            'type' => 'income',
        ]);

        return [$user, $space, $account, $category];
    }

    public function test_new_movement_credit_creates_agreement_installment_receipt_movement_and_reconciliation(): void
    {
        [$user, $space, $account, $category] = $this->createContext();

        $response = $this->actingAs($user)
            ->postJson("/api/spaces/{$space->id}/ofx/reconcile", [
                'account_id' => $account->id,
                'transactions' => [
                    [
                        'fitid' => 'FITID-CRED-001',
                        'amount_cents' => 25050,
                        'type' => 'credit',
                        'posted_at' => '2026-11-10',
                        'memo' => 'PIX RECEBIDO CLIENTE',
                        'action' => 'new_movement',
                        'category_id' => $category->id,
                        'description' => 'Recebimento Avulso Pix',
                    ],
                ],
            ]);

        $response->assertStatus(200)
            ->assertJson([
                'data' => [
                    'reconciled_count' => 1,
                    'ignored_count' => 0,
                ],
            ]);

        $this->assertDatabaseHas('agreements', [
            'space_id' => $space->id,
            'category_id' => $category->id,
            'total_cents' => 25050,
            'installment_count' => 1,
        ]);

        $agreement = Agreement::where('space_id', $space->id)->firstOrFail();

        $this->assertDatabaseHas('installments', [
            'space_id' => $space->id,
            'agreement_id' => $agreement->id,
            'number' => 1,
            'amount_cents' => 25050,
            'received_cents' => 25050,
        ]);

        $this->assertDatabaseHas('receipts', [
            'space_id' => $space->id,
            'account_id' => $account->id,
            'amount_cents' => 25050,
        ]);

        $this->assertDatabaseHas('account_movements', [
            'account_id' => $account->id,
            'amount_cents' => 25050,
        ]);

        $this->assertDatabaseHas('reconciled_transactions', [
            'space_id' => $space->id,
            'account_id' => $account->id,
            'fitid' => 'FITID-CRED-001',
            'type' => 'credit',
            'amount_cents' => 25050,
            'matched_type' => 'new_movement_agreement',
            'matched_id' => $agreement->id,
        ]);

        $this->assertSame(35050, $account->fresh()->balanceCents());
    }

    public function test_new_movement_debit_remains_preserved(): void
    {
        [$user, $space, $account] = $this->createContext();
        $expenseCategory = Category::create([
            'space_id' => $space->id,
            'name' => 'Despesas Avulsas',
            'type' => 'expense',
        ]);

        $response = $this->actingAs($user)
            ->postJson("/api/spaces/{$space->id}/ofx/reconcile", [
                'account_id' => $account->id,
                'transactions' => [
                    [
                        'fitid' => 'FITID-DEB-001',
                        'amount_cents' => 4000,
                        'type' => 'debit',
                        'posted_at' => '2026-11-10',
                        'memo' => 'TARIFA BANCARIA',
                        'action' => 'new_movement',
                        'category_id' => $expenseCategory->id,
                        'description' => 'Tarifa Mensal',
                    ],
                ],
            ]);

        $response->assertStatus(200)
            ->assertJson(['data' => ['reconciled_count' => 1, 'ignored_count' => 0]]);

        $this->assertSame(6000, $account->fresh()->balanceCents());
    }

    public function test_mixed_batch_with_debit_and_credit_updates_balance_consistently(): void
    {
        [$user, $space, $account, $incomeCategory] = $this->createContext();
        $expenseCategory = Category::create([
            'space_id' => $space->id,
            'name' => 'Despesas',
            'type' => 'expense',
        ]);

        $response = $this->actingAs($user)
            ->postJson("/api/spaces/{$space->id}/ofx/reconcile", [
                'account_id' => $account->id,
                'transactions' => [
                    [
                        'fitid' => 'FITID-MIX-1',
                        'amount_cents' => 3000,
                        'type' => 'debit',
                        'posted_at' => '2026-11-10',
                        'memo' => 'DEB 1',
                        'action' => 'new_movement',
                        'category_id' => $expenseCategory->id,
                    ],
                    [
                        'fitid' => 'FITID-MIX-2',
                        'amount_cents' => 8000,
                        'type' => 'credit',
                        'posted_at' => '2026-11-11',
                        'memo' => 'CRED 1',
                        'action' => 'new_movement',
                        'category_id' => $incomeCategory->id,
                    ],
                    [
                        'fitid' => 'FITID-MIX-3',
                        'amount_cents' => 2000,
                        'type' => 'credit',
                        'posted_at' => '2026-11-12',
                        'memo' => 'CRED 2',
                        'action' => 'new_movement',
                        'category_id' => $incomeCategory->id,
                    ],
                ],
            ]);

        $response->assertStatus(200)
            ->assertJson(['data' => ['reconciled_count' => 3, 'ignored_count' => 0]]);

        // 10000 - 3000 + 8000 + 2000 = 17000
        $this->assertSame(17000, $account->fresh()->balanceCents());
        $this->assertSame(2, Agreement::where('space_id', $space->id)->count());
        $this->assertSame(1, Payable::where('space_id', $space->id)->count());
    }

    public function test_idempotency_and_reimport_of_same_credit_fitid_does_not_duplicate(): void
    {
        [$user, $space, $account, $category] = $this->createContext();

        $payload = [
            'account_id' => $account->id,
            'transactions' => [
                [
                    'fitid' => 'FITID-IDEM-001',
                    'amount_cents' => 5000,
                    'type' => 'credit',
                    'posted_at' => '2026-11-10',
                    'memo' => 'PIX',
                    'action' => 'new_movement',
                    'category_id' => $category->id,
                ],
                [
                    'fitid' => 'FITID-IDEM-001',
                    'amount_cents' => 5000,
                    'type' => 'credit',
                    'posted_at' => '2026-11-10',
                    'memo' => 'PIX',
                    'action' => 'new_movement',
                    'category_id' => $category->id,
                ],
            ],
        ];

        $this->actingAs($user)
            ->postJson("/api/spaces/{$space->id}/ofx/reconcile", $payload)
            ->assertStatus(200)
            ->assertJson(['data' => ['reconciled_count' => 1, 'ignored_count' => 0]]);

        // Reimportação em nova requisição
        $this->actingAs($user)
            ->postJson("/api/spaces/{$space->id}/ofx/reconcile", [
                'account_id' => $account->id,
                'transactions' => [$payload['transactions'][0]],
            ])
            ->assertStatus(200)
            ->assertJson(['data' => ['reconciled_count' => 0, 'ignored_count' => 0]]);

        $this->assertSame(15000, $account->fresh()->balanceCents());
        $this->assertSame(1, Agreement::where('space_id', $space->id)->count());
        $this->assertSame(1, ReconciledTransaction::where('space_id', $space->id)->count());
    }

    public function test_isolation_idor_rbac_and_mass_assignment_protection_on_credit(): void
    {
        [$user, $space, $account, $category] = $this->createContext();

        $otherUser = User::factory()->create();
        $otherSpace = $otherUser->spaces()->where('kind', Space::PJ)->firstOrFail();
        $otherAccount = $otherSpace->accounts()->create([
            'name' => 'Conta Outro Espaço',
            'opening_balance_cents' => 50000,
            'opening_balance_date' => '2026-01-01',
        ]);
        $otherCategory = Category::create([
            'space_id' => $otherSpace->id,
            'name' => 'Categoria Outro Espaço',
            'type' => 'income',
        ]);

        // 1. Categoria de outro espaço -> 404
        $this->actingAs($user)
            ->postJson("/api/spaces/{$space->id}/ofx/reconcile", [
                'account_id' => $account->id,
                'transactions' => [[
                    'fitid' => 'FITID-IDOR-CAT',
                    'amount_cents' => 1000,
                    'type' => 'credit',
                    'posted_at' => '2026-11-10',
                    'action' => 'new_movement',
                    'category_id' => $otherCategory->id,
                ]],
            ])
            ->assertStatus(404);

        // 2. Conta de outro espaço -> 404
        $this->actingAs($user)
            ->postJson("/api/spaces/{$space->id}/ofx/reconcile", [
                'account_id' => $otherAccount->id,
                'transactions' => [[
                    'fitid' => 'FITID-IDOR-ACC',
                    'amount_cents' => 1000,
                    'type' => 'credit',
                    'posted_at' => '2026-11-10',
                    'action' => 'new_movement',
                    'category_id' => $category->id,
                ]],
            ])
            ->assertStatus(404);

        // 3. Usuário sem permissão no espaço -> 403 ou 404
        $this->actingAs($otherUser)
            ->postJson("/api/spaces/{$space->id}/ofx/reconcile", [
                'account_id' => $account->id,
                'transactions' => [[
                    'fitid' => 'FITID-UNAUTH',
                    'amount_cents' => 1000,
                    'type' => 'credit',
                    'posted_at' => '2026-11-10',
                    'action' => 'new_movement',
                    'category_id' => $category->id,
                ]],
            ])
            ->assertStatus(404);

        // 4. Tentativa de manipular space_id no payload não altera o space_id do Agreement criado
        $this->actingAs($user)
            ->postJson("/api/spaces/{$space->id}/ofx/reconcile", [
                'account_id' => $account->id,
                'space_id' => $otherSpace->id,
                'transactions' => [[
                    'fitid' => 'FITID-MASS-ASSIGN',
                    'amount_cents' => 1000,
                    'type' => 'credit',
                    'posted_at' => '2026-11-10',
                    'action' => 'new_movement',
                    'category_id' => $category->id,
                    'space_id' => $otherSpace->id,
                ]],
            ])
            ->assertStatus(200);

        $this->assertDatabaseHas('agreements', [
            'space_id' => $space->id,
            'total_cents' => 1000,
        ]);
        $this->assertSame(0, Agreement::where('space_id', $otherSpace->id)->count());
        $this->assertNotContains('space_id', (new Agreement)->getFillable());
    }

    public function test_closed_accounting_period_blocks_credit_and_rollback_preserves_state(): void
    {
        [$user, $space, $account, $category] = $this->createContext();

        $space->update(['closed_until' => '2026-11-15']);

        $this->actingAs($user)
            ->postJson("/api/spaces/{$space->id}/ofx/reconcile", [
                'account_id' => $account->id,
                'transactions' => [[
                    'fitid' => 'FITID-CLOSED-001',
                    'amount_cents' => 5000,
                    'type' => 'credit',
                    'posted_at' => '2026-11-10',
                    'action' => 'new_movement',
                    'category_id' => $category->id,
                ]],
            ])
            ->assertStatus(422);

        $this->assertSame(10000, $account->fresh()->balanceCents());
        $this->assertSame(0, Agreement::where('space_id', $space->id)->count());
    }

    public function test_rollback_reverts_valid_credit_when_subsequent_item_fails(): void
    {
        [$user, $space, $account, $category] = $this->createContext();

        $this->actingAs($user)
            ->postJson("/api/spaces/{$space->id}/ofx/reconcile", [
                'account_id' => $account->id,
                'transactions' => [
                    [
                        'fitid' => 'FITID-RB-1',
                        'amount_cents' => 5000,
                        'type' => 'credit',
                        'posted_at' => '2026-11-10',
                        'action' => 'new_movement',
                        'category_id' => $category->id,
                    ],
                    [
                        'fitid' => 'FITID-RB-2',
                        'amount_cents' => 1000,
                        'type' => 'debit',
                        'posted_at' => '2026-11-10',
                        'action' => 'new_movement',
                        'category_id' => 999999,
                    ],
                ],
            ])
            ->assertStatus(404);

        $this->assertSame(10000, $account->fresh()->balanceCents());
        $this->assertSame(0, Agreement::where('space_id', $space->id)->count());
        $this->assertSame(0, Installment::where('space_id', $space->id)->count());
        $this->assertSame(0, Receipt::where('space_id', $space->id)->count());
        $this->assertSame(0, AccountMovement::where('account_id', $account->id)->count());
        $this->assertSame(0, ReconciledTransaction::where('space_id', $space->id)->count());
    }
}
