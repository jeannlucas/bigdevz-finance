<?php

namespace Tests\Feature;

use App\Models\Account;
use App\Models\Payable;
use App\Models\PluggyImportedTransaction;
use App\Models\PluggyItem;
use App\Models\PluggySyncLog;
use App\Models\PushSubscription;
use App\Models\Space;
use App\Models\User;
use App\Services\Push\PushKeys;
use App\Services\Push\PushTransport;
use GuzzleHttp\Client;
use GuzzleHttp\Handler\MockHandler;
use GuzzleHttp\HandlerStack;
use GuzzleHttp\Middleware;
use GuzzleHttp\Psr7\Response;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Minishlink\WebPush\VAPID;
use Tests\TestCase;

class PushNotificationsTest extends TestCase
{
    use RefreshDatabase;

    private const ENDPOINT = 'https://fcm.googleapis.com/fcm/send/aparelho-1';

    private User $user;

    private Space $space;

    /** @var list<array{title: string, body: string, kind: string, space_id: int|null}> */
    private array $delivered = [];

    /** @var array{sent: int, expired: bool} */
    private array $outcome = ['sent' => 1, 'expired' => false];

    protected function setUp(): void
    {
        parent::setUp();
        $this->user = User::factory()->create();
        $this->space = Space::where('user_id', $this->user->id)->where('kind', 'PF')->firstOrFail();
        config([
            'pluggy.enabled' => true,
            'pluggy.synthetic_transport' => true,
            'pluggy.manual_sync_cooldown_seconds' => 0,
            'pluggy.allowed_owner_emails' => [strtolower($this->user->email)],
            'pluggy.encryption_key_version' => 1,
            'pluggy.encryption_keys' => [1 => 'synthetic-pluggy-key-v1-for-tests-only-32'],
        ]);
        $this->actingAs($this->user);
        $this->mock(PushTransport::class)->shouldReceive('send')->andReturnUsing(function (iterable $subscriptions, string $payload): array {
            $this->delivered[] = json_decode($payload, true);

            return [
                'sent' => $this->outcome['sent'],
                'expired' => $this->outcome['expired'] ? [$subscriptions[0]->id] : [],
                'failed' => [],
            ];
        });
    }

    /** @return array{endpoint: string, p256dh: string, auth: string} */
    private function device(string $endpoint = self::ENDPOINT): array
    {
        return [
            'endpoint' => $endpoint,
            'p256dh' => VAPID::createVapidKeys()['publicKey'],
            'auth' => rtrim(strtr(base64_encode(random_bytes(16)), '+/', '-_'), '='),
        ];
    }

    private function activate(string $endpoint = self::ENDPOINT): void
    {
        $this->postJson('/api/push/subscriptions', $this->device($endpoint))->assertNoContent();
    }

    private function payable(int $daysFromToday, string $name = 'Aluguel'): Payable
    {
        return Payable::create([
            'space_id' => $this->space->id, 'kind' => Payable::SINGLE, 'description' => $name,
            'amount_cents' => 123456, 'paid_cents' => 0,
            'due_date' => now(config('finance.timezone'))->addDays($daysFromToday)->toDateString(),
        ]);
    }

    private function remind(): void
    {
        $this->artisan('notifications:send')->assertSuccessful();
    }

    private function connectBank(): PluggyItem
    {
        $account = Account::forceCreate([
            'space_id' => $this->space->id, 'name' => 'Conta Teste',
            'opening_balance_cents' => 0, 'opening_balance_date' => now()->subDays(30)->toDateString(),
        ]);
        $this->postJson('/api/pluggy/connection', [
            'client_id' => 'synthetic-client-id-1234', 'client_secret' => 'synthetic-secret-1234',
        ])->assertCreated();
        $id = $this->postJson('/api/pluggy/items', ['pluggy_item_id' => 'item-1'])->assertCreated()->json('item.id');
        $this->postJson("/api/pluggy/items/{$id}/links", ['links' => [[
            'pluggy_account_id' => 'syn-mp-checking', 'pluggy_account_name' => 'Conta Corrente', 'pluggy_account_type' => 'BANK',
            'space_id' => $this->space->id, 'account_id' => $account->id,
            'import_from_date' => now()->subDays(6)->toDateString(),
        ]]])->assertCreated();

        return PluggyItem::findOrFail($id);
    }

    public function test_requires_login(): void
    {
        $this->app['auth']->forgetGuards();
        $this->getJson('/api/push')->assertUnauthorized();
    }

    public function test_server_keys_are_created_once_and_the_private_one_is_never_exposed(): void
    {
        $first = $this->getJson('/api/push')->assertOk()
            ->assertJsonPath('data.preferences', ['due' => true, 'bank' => true, 'connection' => true]);
        $second = $this->getJson('/api/push')->assertOk();

        $this->assertSame($first->json('data.public_key'), $second->json('data.public_key'));
        $private = app(PushKeys::class)->vapid()['privateKey'];
        $this->assertStringNotContainsString($private, $first->getContent());
        $this->assertNotSame($private, DB::table('push_keys')->value('private_key'));
    }

    public function test_only_known_push_services_are_accepted(): void
    {
        foreach ([
            'http://fcm.googleapis.com/x', 'https://127.0.0.1/x', 'https://fcm.googleapis.com.exemplo.com/x',
            'https://exemplo.com/fcm.googleapis.com', 'https://fcm.googleapis.com:8080/x', 'https://a@fcm.googleapis.com/x',
        ] as $endpoint) {
            $this->postJson('/api/push/subscriptions', $this->device($endpoint))->assertUnprocessable();
        }
        $this->activate('https://web.push.apple.com/abc');
        $this->assertSame(1, PushSubscription::count());
    }

    public function test_device_belongs_to_the_last_person_who_activated_it(): void
    {
        $this->activate();
        $other = User::factory()->create();
        $this->actingAs($other)->postJson('/api/push/subscriptions', $this->device())->assertNoContent();
        $this->assertSame([$other->id], PushSubscription::pluck('user_id')->all());

        // Outra pessoa não consegue desativar o aparelho alheio.
        $this->actingAs($this->user)->postJson('/api/push/unsubscribe', ['endpoint' => self::ENDPOINT])->assertNoContent();
        $this->assertSame(1, PushSubscription::count());
        $this->actingAs($other)->postJson('/api/push/unsubscribe', ['endpoint' => self::ENDPOINT])->assertNoContent();
        $this->assertSame(0, PushSubscription::count());
    }

    public function test_daily_summary_is_friendly_private_and_sent_once(): void
    {
        $this->activate();
        $this->payable(0);
        $this->payable(0, 'Internet');
        $this->payable(-3, 'Luz');
        $this->payable(2, 'Escola');

        $this->remind();
        $this->remind();

        $this->assertCount(1, $this->delivered);
        $this->assertSame('2 contas vencem hoje', $this->delivered[0]['title']);
        $this->assertSame('E 1 conta está atrasada. Toque para ver.', $this->delivered[0]['body']);
        $this->assertSame($this->space->id, $this->delivered[0]['space_id']);
        $this->assertStringNotContainsString('Aluguel', json_encode($this->delivered));
        $this->assertStringNotContainsString('1.234', json_encode($this->delivered));

        $this->travel(1)->days();
        $this->remind();
        $this->assertSame('Já verificou suas contas hoje?', $this->delivered[1]['title']);
        $this->assertSame('3 contas estão atrasadas. Toque para ver.', $this->delivered[1]['body']);
    }

    public function test_tap_opens_the_space_of_what_is_due_today(): void
    {
        $this->activate();
        $company = Space::where('user_id', $this->user->id)->where('kind', 'PJ')->firstOrFail();
        $this->payable(-3);
        $this->payable(0)->forceFill(['space_id' => $company->id])->save();

        $this->remind();
        $this->assertSame('1 conta vence hoje', $this->delivered[0]['title']);
        $this->assertSame($company->id, $this->delivered[0]['space_id']);
    }

    public function test_nothing_is_sent_without_reason_or_when_turned_off_or_dismissed(): void
    {
        $this->activate();
        $this->remind();
        $payable = $this->payable(0);
        $this->patchJson('/api/push/preferences', ['due' => false])->assertOk()->assertJsonPath('data.due', false);
        $this->remind();
        $this->patchJson('/api/push/preferences', ['due' => true, 'connection' => false])->assertOk()
            ->assertJsonPath('data', ['due' => true, 'bank' => true, 'connection' => false]);
        $this->postJson("/api/spaces/{$this->space->id}/alerts/payable:{$payable->id}:today/dismiss")->assertOk();
        $this->remind();

        $this->assertSame([], $this->delivered);
    }

    public function test_failed_delivery_is_retried_and_expired_device_is_removed(): void
    {
        $this->activate();
        $this->payable(0);
        $this->outcome = ['sent' => 0, 'expired' => false];
        $this->remind();
        $this->assertSame(0, DB::table('push_deliveries')->count());

        $this->outcome = ['sent' => 0, 'expired' => true];
        $this->remind();
        $this->assertSame(0, PushSubscription::count());
        $this->postJson('/api/push/test')->assertUnprocessable();
    }

    public function test_scheduled_sync_imports_and_then_invites_to_check(): void
    {
        $this->activate();
        $this->connectBank();
        $this->travel(5)->minutes();
        $this->artisan('pluggy:sync-scheduled')->assertSuccessful();
        $count = PluggyImportedTransaction::where('space_id', $this->space->id)->toCheck()->count();
        $this->assertGreaterThan(1, $count);

        $this->remind();
        $this->remind();
        $this->assertCount(1, $this->delivered);
        $this->assertSame('Já conferiu suas contas hoje?', $this->delivered[0]['title']);
        $this->assertSame("Chegaram {$count} movimentos novos do banco. Vamos conferir?", $this->delivered[0]['body']);

        // No dia seguinte, sem novidade, não insiste.
        $this->travel(1)->days();
        $this->remind();
        $this->assertCount(1, $this->delivered);
    }

    public function test_connection_problem_warns_once_per_episode(): void
    {
        $this->activate();
        $item = $this->connectBank();
        $item->update(['consent_expires_at' => now()->addDays(3), 'last_synced_at' => now()]);
        $this->remind();
        $this->remind();
        $this->assertSame(['A autorização do banco está para vencer'], array_column($this->delivered, 'title'));

        $item->update(['consent_expires_at' => now()->addYear(), 'last_synced_at' => now()->subHours(2)]);
        PluggySyncLog::create([
            'pluggy_connection_id' => $item->pluggy_connection_id, 'user_id' => $this->user->id, 'pluggy_item_id' => $item->id,
            'trigger' => 'scheduled', 'status' => 'failed', 'error_code' => 'SYNC_ERROR', 'started_at' => now(), 'finished_at' => now(),
        ]);
        $this->remind();
        $this->assertCount(1, $this->delivered);

        $item->update(['last_synced_at' => now()->subDays(2)]);
        $this->remind();
        $this->remind();
        $this->assertCount(2, $this->delivered);
        $this->assertSame('Seu banco não está atualizando', $this->delivered[1]['title']);
    }

    public function test_bell_shows_bank_alerts_and_marks_everything_as_read(): void
    {
        $item = $this->connectBank();
        $this->postJson("/api/pluggy/items/{$item->id}/sync")->assertOk();
        $item->update(['consent_expires_at' => now()->subDay()]);
        $this->payable(-1);

        $alerts = $this->getJson("/api/spaces/{$this->space->id}/alerts")->assertOk();
        $types = array_column($alerts->json('data'), 'type');
        $this->assertSame(['payable_overdue', 'bank_to_check', 'bank_connection'], $types);
        $alerts->assertJsonPath('meta.unread_active_count', 3);

        $this->postJson("/api/spaces/{$this->space->id}/alerts/read-all")->assertOk()->assertJsonPath('data.read', 3);
        $this->getJson("/api/spaces/{$this->space->id}/alerts/badge")->assertJsonPath('data.unread_active_count', 0);

        // Na empresa, só quem cuida do financeiro recebe os avisos do banco.
        $company = Space::where('user_id', $this->user->id)->where('kind', 'PJ')->firstOrFail();
        [$operator, $financial] = User::factory()->count(2)->create()->all();
        $company->members()->attach([$operator->id => ['role' => Space::ROLE_OPERATOR], $financial->id => ['role' => Space::ROLE_FINANCIAL]]);
        $this->assertFalse($company->canCheckBank($operator));
        $this->assertTrue($company->canCheckBank($financial));
    }

    public function test_real_transport_encrypts_and_signs_the_message(): void
    {
        $sentRequests = [];
        $stack = HandlerStack::create(new MockHandler([new Response(201), new Response(410), new Response(500)]));
        $stack->push(Middleware::history($sentRequests));
        $transport = new PushTransport(new PushKeys, new Client(['handler' => $stack]));
        $subscription = PushSubscription::create([
            ...$this->device(), 'endpoint_hash' => PushSubscription::hashOf(self::ENDPOINT), 'user_id' => $this->user->id,
        ]);

        $this->assertSame(1, $transport->send([$subscription], '{"title":"segredo"}')['sent']);
        $this->assertSame([$subscription->id], $transport->send([$subscription], '{}')['expired']);
        $this->assertSame([500], $transport->send([$subscription], '{}')['failed']);

        $request = $sentRequests[0]['request'];
        $this->assertSame('aes128gcm', $request->getHeaderLine('Content-Encoding'));
        $this->assertStringStartsWith('vapid t=', $request->getHeaderLine('Authorization'));
        $this->assertStringNotContainsString('segredo', (string) $request->getBody());
    }
}
