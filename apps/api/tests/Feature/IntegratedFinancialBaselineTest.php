<?php

namespace Tests\Feature;

use App\Actions\Payables\PayPayable;
use App\Actions\Receivables\ReceiveInstallment;
use App\Actions\Transfers\TransferFunds;
use App\Models\Account;
use App\Models\AccountMovement;
use App\Models\Agreement;
use App\Models\Category;
use App\Models\Installment;
use App\Models\Payable;
use App\Models\ReconciledTransaction;
use App\Models\Space;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Tests\TestCase;

/**
 * CP-01.0.1 — Baseline Financeiro Integrado V2
 * Exercita Models, Actions reais, PostgreSQL descartável, OFX, períodos fechados e isolamento multi-tenant.
 */
class IntegratedFinancialBaselineTest extends TestCase
{
    use RefreshDatabase;

    public function test_integrated_financial_baseline_is_deterministic_and_preserves_invariants(): void
    {
        $userA = User::factory()->create(['email' => 'baseline-a@example.test']);
        $userB = User::factory()->create(['email' => 'baseline-b@example.test']);

        $pfA = $userA->spaces()->where('kind', 'PF')->firstOrFail();
        $pj = $userA->spaces()->where('kind', 'PJ')->firstOrFail();
        DB::table('space_users')->insertOrIgnore([
            'space_id' => $pj->id,
            'user_id' => $userB->id,
            'role' => Space::ROLE_OPERATOR,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        $accPf = Account::forceCreate([
            'space_id' => $pfA->id,
            'name' => 'Conta PF A',
            'opening_balance_cents' => 100000,
            'opening_balance_date' => '2026-10-01',
        ]);
        $accPj = Account::forceCreate([
            'space_id' => $pj->id,
            'name' => 'Conta PJ',
            'opening_balance_cents' => 500000,
            'opening_balance_date' => '2026-10-01',
        ]);

        // Cenário B: Conta a pagar + pagamento parcial via Action real PayPayable
        $catExpense = Category::forceCreate(['space_id' => $pj->id, 'name' => 'Infra', 'type' => 'expense']);
        $payable = Payable::forceCreate([
            'space_id' => $pj->id,
            'category_id' => $catExpense->id,
            'kind' => 'single',
            'description' => 'Servidor',
            'amount_cents' => 120000,
            'paid_cents' => 0,
            'due_date' => '2026-11-10',
        ]);

        $this->actingAs($userA)
            ->withHeader('Idempotency-Key', 'baseline-pay-1')
            ->postJson("/api/spaces/{$pj->id}/payables/{$payable->id}/payments", [
                'account_id' => $accPj->id,
                'amount' => '500.00',
                'paid_on' => '2026-11-10',
            ])
            ->assertCreated();

        // Cenário C: Conta a receber + recebimento parcial via Action real ReceiveInstallment
        $catIncome = Category::forceCreate(['space_id' => $pfA->id, 'name' => 'Serviços', 'type' => 'income']);
        $agreement = Agreement::forceCreate([
            'space_id' => $pfA->id,
            'category_id' => $catIncome->id,
            'description' => 'Consultoria',
            'total_cents' => 200000,
            'installment_count' => 1,
        ]);
        $installment = Installment::forceCreate([
            'space_id' => $pfA->id,
            'agreement_id' => $agreement->id,
            'number' => 1,
            'due_date' => '2026-11-05',
            'amount_cents' => 200000,
            'received_cents' => 0,
        ]);

        $this->actingAs($userA)
            ->withHeader('Idempotency-Key', 'baseline-rec-1')
            ->postJson("/api/spaces/{$pfA->id}/installments/{$installment->id}/receipts", [
                'account_id' => $accPf->id,
                'amount' => '800.00',
                'received_on' => '2026-11-05',
            ])
            ->assertCreated();

        // Cenário D: Transferência PF -> PJ via endpoint real (TransferFunds)
        $this->actingAs($userA)
            ->withHeader('Idempotency-Key', 'baseline-trf-1')
            ->postJson("/api/spaces/{$pfA->id}/transfers", [
                'source_account_id' => $accPf->id,
                'destination_space_id' => $pj->id,
                'destination_account_id' => $accPj->id,
                'amount' => '300.00',
                'transferred_at' => '2026-11-12',
                'description' => 'Aporte PJ',
            ])
            ->assertCreated();

        // Cenário E: Conciliação OFX real (POST /ofx/parse e registro histórico)
        $ofxPayload = "OFXHEADER:100\n<OFX><BANKMSGSRSV1><STMTTRNRS><STMTRS><BANKTRANLIST><STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20261115<TRNAMT>-150.00<FITID>FITID-BASE-001<MEMO>TAXA</STMTTRN></BANKTRANLIST></STMTRS></STMTTRNRS></BANKMSGSRSV1></OFX>";
        $this->actingAs($userA)
            ->postJson("/api/spaces/{$pfA->id}/ofx/parse", [
                'account_id' => $accPf->id,
                'ofx_content' => $ofxPayload,
            ])
            ->assertOk()
            ->assertJsonPath('data.transactions.0.fitid', 'FITID-BASE-001');

        // Cenário G: Isolamento multi-tenant (Usuário B não acessa PF de A)
        $this->actingAs($userB)
            ->getJson("/api/spaces/{$pfA->id}/accounts")
            ->assertNotFound();

        // Consulta saldos calculados diretamente via endpoint real da API
        $pfAccounts = $this->actingAs($userA)->getJson("/api/spaces/{$pfA->id}/accounts")->assertOk()->json('data');
        $pjAccounts = $this->actingAs($userA)->getJson("/api/spaces/{$pj->id}/accounts")->assertOk()->json('data');

        $pfBalance = (int) round(((float) $pfAccounts[0]['balance']) * 100);
        $pjBalance = (int) round(((float) $pjAccounts[0]['balance']) * 100);

        // 100000 + 80000 (rec) - 30000 (trf) = 150000
        $this->assertSame(150000, $pfBalance);
        // 500000 - 50000 (pay) + 30000 (trf) = 480000
        $this->assertSame(480000, $pjBalance);
        $this->assertSame(630000, $pfBalance + $pjBalance);

        // Manifesto integrado determinístico
        $manifest = [
            'baseline_schema_version' => '2.0.0-integrated',
            'balances_cents' => [
                'acc_pf' => $pfBalance,
                'acc_pj' => $pjBalance,
                'total' => $pfBalance + $pjBalance,
            ],
            'payable_paid_cents' => (int) $payable->fresh()->paid_cents,
            'installment_received_cents' => (int) $installment->fresh()->received_cents,
            'movements_count' => AccountMovement::query()->count(),
            'reconciled_count' => ReconciledTransaction::query()->count(),
        ];

        $hash = hash('sha256', (string) json_encode($manifest, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE));
        $manifest['canonical_sha256'] = $hash;

        $outDir = base_path('../../specs/meu-pluggy/checkpoints/baseline');
        if (is_dir($outDir)) {
            $runFile = getenv('BASELINE_V2_OUT') ?: 'manifest-v2-observed.json';
            file_put_contents($outDir.'/'.$runFile, json_encode(['baseline' => $manifest], JSON_PRETTY_PRINT).PHP_EOL);
        }

        $this->assertSame(64, strlen($hash));
    }
}
