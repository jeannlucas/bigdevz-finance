<?php

namespace Tests\Feature;

use App\Models\Account;
use App\Models\PluggyConnection;
use App\Models\PluggyImportedTransaction;
use App\Models\Space;
use App\Models\User;
use App\Services\Pluggy\PluggyEncryptionService;
use App\Services\Pluggy\PluggyHttpTransportInterface;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class PluggyByocIntegrationTest extends TestCase
{
    use RefreshDatabase;

    private function configureFeature(User $owner, bool $enabled = true, bool $allowGuests = false): void
    {
        config([
            'pluggy.enabled' => $enabled,
            'pluggy.allow_guests' => $allowGuests,
            'pluggy.manual_sync_cooldown_seconds' => 0,
            'pluggy.allowed_owner_emails' => [strtolower($owner->email)],
            'pluggy.encryption_key_version' => 1,
            'pluggy.encryption_keys' => [
                1 => 'synthetic-pluggy-key-v1-for-tests-only-32',
                2 => 'synthetic-pluggy-key-v2-for-tests-only-32',
            ],
        ]);
    }

    public function test_pluggy_is_disabled_by_default_and_blocks_guests(): void
    {
        $owner = User::factory()->create(['email' => 'owner@example.com']);
        $guest = User::factory()->create(['email' => 'guest@example.com']);

        config(['pluggy.enabled' => false]);
        $this->actingAs($owner)->getJson('/api/pluggy/status')
            ->assertOk()
            ->assertJson(['enabled' => false, 'allowed_for_user' => false]);

        $this->configureFeature($owner, true, false);
        $this->actingAs($guest)->getJson('/api/pluggy/status')
            ->assertOk()
            ->assertJson(['enabled' => false, 'allowed_for_user' => false]);

        $this->actingAs($owner)->getJson('/api/pluggy/status')
            ->assertOk()
            ->assertJson(['enabled' => true, 'allowed_for_user' => true]);
    }

    public function test_encryption_versioning_and_key_rotation(): void
    {
        $user = User::factory()->create();
        $this->configureFeature($user);

        /** @var PluggyEncryptionService $enc */
        $enc = app(PluggyEncryptionService::class);
        $encId = $enc->encrypt('synthetic-client-id', 1);
        $encSecret = $enc->encrypt('synthetic-client-secret', 1);

        $conn = PluggyConnection::create([
            'user_id' => $user->id,
            'label' => 'Meu Pluggy',
            'client_id_encrypted' => $encId['ciphertext'],
            'client_secret_encrypted' => $encSecret['ciphertext'],
            'encryption_key_version' => 1,
        ]);

        $rotated = $enc->rotateConnectionKeys($conn, 2);
        $this->assertSame(2, $rotated->encryption_key_version);
        $this->assertSame('synthetic-client-id', $enc->decrypt($rotated->client_id_encrypted, 2));
        $this->assertSame('synthetic-client-secret', $enc->decrypt($rotated->client_secret_encrypted, 2));
    }

    public function test_full_sync_pagination_pending_unsupported_currency_and_dedup(): void
    {
        // As transações do cenário são fixas em dezembro; a importação só busca os últimos 30 dias.
        $this->travelTo('2026-12-10 12:00:00');

        $owner = User::factory()->create(['email' => 'owner@example.com']);
        $otherUser = User::factory()->create(['email' => 'other@example.com']);
        $this->configureFeature($owner);

        $space = Space::where('user_id', $owner->id)->where('kind', 'PF')->firstOrFail();
        $account = Account::forceCreate([
            'space_id' => $space->id,
            'name' => 'Conta Teste',
            'opening_balance_cents' => 0,
            'opening_balance_date' => '2026-01-01',
        ]);

        $this->app->bind(PluggyHttpTransportInterface::class, fn () => new class implements PluggyHttpTransportInterface
        {
            public function request(string $method, string $url, array $headers = [], array $query = [], ?array $jsonBody = null, int $timeoutSeconds = 15): array
            {
                if (str_ends_with($url, '/auth')) {
                    return ['status' => 200, 'headers' => [], 'body' => json_encode(['apiKey' => 'synthetic-api-key'])];
                }
                if (str_contains($url, '/items/')) {
                    return ['status' => 200, 'headers' => [], 'body' => json_encode([
                        'id' => 'item-1',
                        'status' => 'UPDATED',
                        'consentExpiresAt' => now()->addDays(30)->toIso8601String(),
                        'connector' => ['id' => 200, 'name' => 'Meu Pluggy'],
                    ])];
                }
                if (str_ends_with($url, '/accounts')) {
                    return ['status' => 200, 'headers' => [], 'body' => json_encode([
                        'results' => [
                            ['id' => 'acc-ext-1', 'name' => 'Conta Principal', 'type' => 'BANK', 'currencyCode' => 'BRL', 'balance' => '1500.25'],
                        ],
                    ])];
                }
                if (str_ends_with($url, '/v2/transactions')) {
                    $after = $query['after'] ?? null;
                    if ($after === null) {
                        return ['status' => 200, 'headers' => [], 'body' => json_encode([
                            'nextCursor' => 'cursor-p2',
                            'results' => [
                                ['id' => 'tx-posted-1', 'description' => 'PIX Recebido', 'amount' => '100.00', 'type' => 'CREDIT', 'status' => 'POSTED', 'currencyCode' => 'BRL', 'date' => '2026-12-01T12:00:00Z'],
                                ['id' => 'tx-pending-1', 'description' => 'Compra Pendente', 'amount' => '50.00', 'type' => 'DEBIT', 'status' => 'PENDING', 'currencyCode' => 'BRL', 'date' => '2026-12-02T12:00:00Z'],
                            ],
                        ])];
                    }

                    return ['status' => 200, 'headers' => [], 'body' => json_encode([
                        'nextCursor' => null,
                        'results' => [
                            ['id' => 'tx-usd-1', 'description' => 'Compra Internacional', 'amount' => '10.00', 'amountInAccountCurrency' => '58.90', 'type' => 'DEBIT', 'status' => 'POSTED', 'currencyCode' => 'USD', 'date' => '2026-12-02T15:00:00Z'],
                        ],
                    ])];
                }

                return ['status' => 404, 'headers' => [], 'body' => '{}'];
            }
        });

        $this->actingAs($owner)->postJson('/api/pluggy/connection', [
            'client_id' => 'synthetic-client-id-1234',
            'client_secret' => 'synthetic-secret-1234',
        ])->assertCreated();

        $itemRes = $this->actingAs($owner)->postJson('/api/pluggy/items', [
            'pluggy_item_id' => 'item-1',
        ])->assertCreated();

        $itemId = $itemRes->json('item.id');

        // Anti-IDOR: outro usuário não acessa item
        $this->actingAs($otherUser)->postJson("/api/pluggy/items/{$itemId}/sync")->assertNotFound();

        $this->actingAs($owner)->postJson("/api/pluggy/items/{$itemId}/links", [
            'links' => [[
                'pluggy_account_id' => 'acc-ext-1',
                'pluggy_account_name' => 'Conta Principal',
                'pluggy_account_type' => 'BANK',
                'space_id' => $space->id,
                'account_id' => $account->id,
            ]],
        ])->assertCreated();

        $syncRes = $this->actingAs($owner)->postJson("/api/pluggy/items/{$itemId}/sync")->assertOk();
        $this->assertSame('success', $syncRes->json('sync_log.status'), json_encode($syncRes->json('sync_log')));
        $this->assertSame(3, $syncRes->json('sync_log.transactions_imported'));
        $this->assertSame(1, $syncRes->json('sync_log.pending_count'));
        $this->assertSame(1, $syncRes->json('sync_log.review_count'));

        // Segunda sincronização não duplica
        $syncRes2 = $this->actingAs($owner)->postJson("/api/pluggy/items/{$itemId}/sync")->assertOk();
        $this->assertSame(0, $syncRes2->json('sync_log.transactions_imported'));

        // Transação PENDING não pode ser liquidada
        $pendingTx = PluggyImportedTransaction::where('pluggy_transaction_id', 'tx-pending-1')->firstOrFail();
        $this->actingAs($owner)->postJson("/api/spaces/{$space->id}/pluggy/inbox/{$pendingTx->id}/reconcile", [
            'action' => 'create_movement',
        ])->assertStatus(422);

        // Transação USD vai para revisão preservando moeda original e proveniência BRL
        $usdTx = PluggyImportedTransaction::where('pluggy_transaction_id', 'tx-usd-1')->firstOrFail();
        $this->assertSame('review', $usdTx->inbox_status);
        $this->assertSame('USD', $usdTx->original_currency_code);
        $this->assertSame(1000, $usdTx->original_amount_cents);
        $this->assertSame(5890, $usdTx->amount_cents);
        $this->assertSame('pluggy_amount_in_account_currency', $usdTx->brl_conversion_provenance);

        // Transação POSTED BRL concilia normalmente
        $postedTx = PluggyImportedTransaction::where('pluggy_transaction_id', 'tx-posted-1')->firstOrFail();
        $this->actingAs($owner)->postJson("/api/spaces/{$space->id}/pluggy/inbox/{$postedTx->id}/reconcile", [
            'action' => 'link_movement',
        ])->assertOk();
    }
}
