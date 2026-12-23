<?php

namespace Tests\Feature;

use App\Models\Agreement;
use App\Models\Payable;
use App\Models\Space;
use App\Models\User;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class AlertsTest extends TestCase
{
    use DatabaseTransactions;

    private User $user;

    private Space $pf;

    private Space $pj;

    protected function setUp(): void
    {
        parent::setUp();
        [$this->user, $this->pf, $this->pj] = $this->userWithSpaces();
        Sanctum::actingAs($this->user);
    }

    public function test_two_payables_due_on_same_date_generate_distinct_alerts_and_dismissing_one_preserves_other(): void
    {
        $yesterday = now(config('finance.timezone'))->subDays(2)->toDateString();

        $p1 = Payable::create([
            'space_id' => $this->pf->id,
            'kind' => Payable::SINGLE,
            'description' => 'Conta de Luz Atrasada',
            'amount_cents' => 15000,
            'paid_cents' => 0,
            'due_date' => $yesterday,
        ]);

        $p2 = Payable::create([
            'space_id' => $this->pf->id,
            'kind' => Payable::SINGLE,
            'description' => 'Conta de Internet Atrasada',
            'amount_cents' => 10000,
            'paid_cents' => 0,
            'due_date' => $yesterday,
        ]);

        // 1. Badge inicial deve indicar 2 alertas ativos não lidos
        $badgeResponse = $this->getJson("/api/spaces/{$this->pf->id}/alerts/badge");
        $badgeResponse->assertOk()
            ->assertJsonPath('data.unread_active_count', 2);

        // 2. Lista de alertas contém ambos
        $listResponse = $this->getJson("/api/spaces/{$this->pf->id}/alerts");
        $listResponse->assertOk();
        $this->assertCount(2, $listResponse->json('data'));

        // 3. Dispensar p1
        $dismissResponse = $this->postJson("/api/spaces/{$this->pf->id}/alerts/payable:{$p1->id}/dismiss");
        $dismissResponse->assertOk()
            ->assertJsonPath('data.is_dismissed', true);

        // 4. Badge cai para 1
        $badgeAfterDismiss = $this->getJson("/api/spaces/{$this->pf->id}/alerts/badge");
        $badgeAfterDismiss->assertOk()
            ->assertJsonPath('data.unread_active_count', 1);

        // 5. Lista ativa agora contém apenas p2
        $listAfterDismiss = $this->getJson("/api/spaces/{$this->pf->id}/alerts");
        $listAfterDismiss->assertOk();
        $items = $listAfterDismiss->json('data');
        $this->assertCount(1, $items);
        $this->assertEquals("payable:{$p2->id}", $items[0]['key']);

        // 6. A obrigação p1 continua existindo normalmente na agenda de contas a pagar
        $this->assertDatabaseHas('payables', [
            'id' => $p1->id,
            'paid_cents' => 0,
        ]);
    }

    public function test_reading_alert_updates_badge_and_keeps_alert_consultable(): void
    {
        $yesterday = now(config('finance.timezone'))->subDays(2)->toDateString();

        $p = Payable::create([
            'space_id' => $this->pf->id,
            'kind' => Payable::SINGLE,
            'description' => 'Conta Para Leitura',
            'amount_cents' => 8000,
            'paid_cents' => 0,
            'due_date' => $yesterday,
        ]);

        // Badge tem 1
        $this->getJson("/api/spaces/{$this->pf->id}/alerts/badge")
            ->assertOk()
            ->assertJsonPath('data.unread_active_count', 1);

        // Marca como lido
        $readResponse = $this->postJson("/api/spaces/{$this->pf->id}/alerts/payable:{$p->id}/read");
        $readResponse->assertOk()
            ->assertJsonPath('data.is_read', true);

        // Badge zera
        $this->getJson("/api/spaces/{$this->pf->id}/alerts/badge")
            ->assertOk()
            ->assertJsonPath('data.unread_active_count', 0);

        // Alerta continua consultável na lista ativa com is_read = true
        $list = $this->getJson("/api/spaces/{$this->pf->id}/alerts");
        $list->assertOk();
        $this->assertCount(1, $list->json('data'));
        $this->assertTrue($list->json('data.0.is_read'));
    }

    public function test_alert_isolation_between_spaces_and_users(): void
    {
        $yesterday = now(config('finance.timezone'))->subDays(2)->toDateString();

        $p = Payable::create([
            'space_id' => $this->pf->id,
            'kind' => Payable::SINGLE,
            'description' => 'Conta PF Isolada',
            'amount_cents' => 5000,
            'paid_cents' => 0,
            'due_date' => $yesterday,
        ]);

        // Dispensa no espaço PF
        $this->postJson("/api/spaces/{$this->pf->id}/alerts/payable:{$p->id}/dismiss")
            ->assertOk();

        // No espaço PJ, o badge é 0 (não vaza p de PF)
        $this->getJson("/api/spaces/{$this->pj->id}/alerts/badge")
            ->assertOk()
            ->assertJsonPath('data.unread_active_count', 0);

        // Outro usuário no mesmo espaço (se houvesse) teria seu próprio estado isolado
        [$otherUser] = $this->userWithSpaces();
        Sanctum::actingAs($otherUser);

        // Tentativa de acessar alertas do espaço PF com outro usuário deve ser bloqueada (404 / 403)
        $this->getJson("/api/spaces/{$this->pf->id}/alerts")
            ->assertNotFound();
    }

    public function test_awaiting_amount_alerts_are_limited_to_next_30_days(): void
    {
        $this->postJson("/api/spaces/{$this->pf->id}/cards", ['name' => 'Visa', 'due_day' => 10])->assertCreated();
        $until = now(config('finance.timezone'))->addDays(30)->toDateString();
        $bills = $this->pf->payables()->whereNull('amount_cents')->orderBy('due_date')->get();
        $expected = $bills->filter(fn ($bill) => $bill->due_date->toDateString() <= $until);
        $this->assertNotEmpty($expected);
        $this->assertGreaterThan($expected->count(), $bills->count());

        $alerts = $this->getJson("/api/spaces/{$this->pf->id}/alerts")->assertOk()->json('data');

        $this->assertSame($expected->pluck('id')->values()->all(), array_column($alerts, 'target_id'));
        $this->getJson("/api/spaces/{$this->pf->id}/alerts/badge")->assertOk()->assertJsonPath('data.unread_active_count', $expected->count());
    }

    public function test_items_due_today_are_listed_with_their_own_dismissal(): void
    {
        $today = now(config('finance.timezone'))->startOfDay();
        $payable = Payable::create([
            'space_id' => $this->pf->id, 'kind' => Payable::SINGLE, 'description' => 'Conta de Luz',
            'amount_cents' => 18990, 'paid_cents' => 0, 'due_date' => $today->toDateString(),
        ]);
        $agreement = $this->agreementDue($today->toDateString());

        $alerts = collect($this->getJson("/api/spaces/{$this->pf->id}/alerts")->assertOk()->json('data'))->keyBy('type');
        $this->assertCount(2, $alerts);
        $this->assertSame('CONTA DE LUZ', $alerts['payable_due_today']['name']);
        $this->assertSame('189.90', $alerts['payable_due_today']['amount']);
        $this->assertFalse($alerts['payable_due_today']['is_critical']);
        $this->assertSame($agreement, $alerts['installment_due_today']['agreement_id']);

        // Dispensar o aviso de hoje não esconde o atraso de amanhã.
        $this->postJson("/api/spaces/{$this->pf->id}/alerts/{$alerts['payable_due_today']['key']}/dismiss")->assertOk();
        $this->getJson("/api/spaces/{$this->pf->id}/alerts/badge")->assertJsonPath('data.unread_active_count', 1);
        $this->travelTo($today->copy()->addDay()->addHours(12));
        $overdue = collect($this->getJson("/api/spaces/{$this->pf->id}/alerts")->json('data'));
        $this->assertTrue($overdue->contains('key', "payable:{$payable->id}"));
    }

    public function test_cancelled_agreements_do_not_generate_alerts(): void
    {
        $id = $this->agreementDue(now(config('finance.timezone'))->subDays(3)->toDateString());
        $this->getJson("/api/spaces/{$this->pf->id}/alerts/badge")->assertJsonPath('data.unread_active_count', 1);

        Agreement::whereKey($id)->update(['cancelled_at' => now()]);

        $this->getJson("/api/spaces/{$this->pf->id}/alerts/badge")->assertJsonPath('data.unread_active_count', 0);
        $this->getJson("/api/spaces/{$this->pf->id}/summary")->assertOk()
            ->assertJsonPath('data.overdue_installments', 0)
            ->assertJsonPath('data.receivable_remaining', '0.00');
    }

    private function agreementDue(string $date): int
    {
        $agreement = $this->pf->agreements()->create([
            'description' => 'Venda', 'total_cents' => 10000,
            'installment_count' => 1, 'first_due_date' => $date,
        ]);
        $agreement->installments()->create([
            'space_id' => $this->pf->id, 'number' => 1, 'amount_cents' => 10000, 'received_cents' => 0, 'due_date' => $date,
        ]);

        return $agreement->id;
    }
}
