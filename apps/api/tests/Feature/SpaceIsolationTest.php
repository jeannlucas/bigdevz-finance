<?php

namespace Tests\Feature;

use App\Models\Account;
use App\Models\PluggyAccountLink;
use App\Models\PluggyImportedTransaction;
use App\Models\Space;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Route;
use Tests\TestCase;

/** Uma pessoa logada não lê nem altera nada do espaço de outra. */
class SpaceIsolationTest extends TestCase
{
    use RefreshDatabase;

    private User $owner;

    private User $stranger;

    private Space $space;

    private Account $account;

    protected function setUp(): void
    {
        parent::setUp();
        [$this->owner, $this->stranger] = User::factory()->count(2)->create()->all();
        $this->space = Space::where('user_id', $this->owner->id)->where('kind', 'PF')->firstOrFail();
        $this->account = Account::forceCreate([
            'space_id' => $this->space->id, 'name' => 'Conta do dono',
            'opening_balance_cents' => 0, 'opening_balance_date' => now()->subDays(40)->toDateString(),
        ]);
        config([
            'pluggy.enabled' => true,
            'pluggy.synthetic_transport' => true,
            'pluggy.manual_sync_cooldown_seconds' => 0,
            'pluggy.allowed_owner_emails' => [strtolower($this->owner->email), strtolower($this->stranger->email)],
            'pluggy.encryption_key_version' => 1,
            'pluggy.encryption_keys' => [1 => 'synthetic-pluggy-key-v1-for-tests-only-32'],
        ]);
    }

    private function link(User $user, string $item, int $status): int
    {
        $this->actingAs($user)->postJson('/api/pluggy/connection', [
            'client_id' => 'synthetic-client-id-1234', 'client_secret' => 'synthetic-secret-1234',
        ])->assertCreated();
        $id = $this->postJson('/api/pluggy/items', ['pluggy_item_id' => $item])->assertCreated()->json('item.id');
        $this->postJson("/api/pluggy/items/{$id}/links", ['links' => [[
            'pluggy_account_id' => 'syn-mp-checking', 'pluggy_account_name' => 'Conta', 'pluggy_account_type' => 'BANK',
            'space_id' => $this->space->id, 'account_id' => $this->account->id,
        ]]])->assertStatus($status);

        return $id;
    }

    public function test_every_space_route_refuses_who_is_not_a_member(): void
    {
        $item = $this->link($this->owner, 'item-dono', 201);
        $this->postJson("/api/pluggy/items/{$item}/sync")->assertOk();
        $transaction = PluggyImportedTransaction::where('space_id', $this->space->id)->toCheck()->firstOrFail();
        $company = Space::where('user_id', $this->owner->id)->where('kind', 'PJ')->firstOrFail();

        $this->actingAs($this->stranger);
        $checked = 0;
        foreach ([$this->space, $company] as $space) {
            foreach (Route::getRoutes() as $route) {
                if (! str_starts_with($route->uri(), 'api/spaces/{space}')) {
                    continue;
                }
                $url = strtr($route->uri(), [
                    '{space}' => $space->id, '{account}' => $this->account->id, '{transaction}' => $transaction->id, '{currency}' => 'USD',
                ]);
                $url = preg_replace('/\{[^}]+\}/', '1', $url);
                foreach (array_diff($route->methods(), ['HEAD', 'OPTIONS']) as $method) {
                    $response = $this->json($method, "/{$url}", ['action' => 'create_movement', 'counterparty_name' => 'INVASOR']);
                    $this->assertContains($response->status(), [403, 404], "{$method} {$route->uri()} respondeu {$response->status()}");
                    $checked++;
                }
            }
        }

        $this->assertGreaterThan(100, $checked);
        $this->assertSame('pending', $transaction->refresh()->inbox_status);
    }

    public function test_bank_cannot_be_linked_to_someone_elses_account(): void
    {
        $this->link($this->stranger, 'item-estranho', 404);
        $this->assertSame(0, PluggyAccountLink::count());
    }
}
