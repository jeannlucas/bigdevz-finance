<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Hash;
use Tests\TestCase;

class AccessTest extends TestCase
{
    use RefreshDatabase;

    private User $owner;

    protected function setUp(): void
    {
        parent::setUp();
        $this->owner = User::factory()->create();
        $this->owner->forceFill(['is_owner' => true])->save();
    }

    /** @return array{int, string} */
    private function invite(string $email = 'Amigo@Example.com'): array
    {
        $response = $this->actingAs($this->owner)
            ->postJson('/api/access/users', ['name' => 'Amigo', 'email' => $email])->assertCreated();

        return [$response->json('data.id'), $response->json('temporary_password')];
    }

    private function login(string $password): string
    {
        $token = $this->postJson('/api/auth/login', [
            'email' => 'amigo@example.com', 'password' => $password, 'device_name' => 'teste',
        ])->assertOk()->json('token');
        $this->app['auth']->forgetGuards();

        return $token;
    }

    public function test_only_the_owner_manages_access(): void
    {
        [$id] = $this->invite();
        $this->actingAs(User::factory()->create());

        $this->getJson('/api/access/users')->assertNotFound();
        $this->postJson('/api/access/users', ['name' => 'Outro', 'email' => 'outro@example.com'])->assertNotFound();
        $this->postJson("/api/access/users/{$id}/password")->assertNotFound();
        $this->patchJson('/api/me', ['name' => 'Esperto', 'is_owner' => true])->assertOk()->assertJsonPath('data.is_owner', false);
        $this->assertDatabaseMissing('users', ['email' => 'outro@example.com']);
    }

    public function test_guest_must_create_a_password_before_using_the_app(): void
    {
        [$id, $temporary] = $this->invite();
        $this->assertMatchesRegularExpression('/^[a-z2-9]{4}(-[a-z2-9]{4}){2}$/', $temporary);
        $this->assertTrue(Hash::check($temporary, User::findOrFail($id)->password));

        $token = $this->login($temporary);
        $this->withToken($token)->getJson('/api/me')->assertOk()->assertJsonPath('data.must_change_password', true);
        $this->getJson('/api/spaces')->assertForbidden();
        $this->postJson('/api/me/password', ['password' => $temporary, 'password_confirmation' => $temporary])
            ->assertJsonValidationErrors('password');
        $this->postJson('/api/me/password', ['password' => 'curta', 'password_confirmation' => 'curta'])
            ->assertJsonValidationErrors('password');
        $this->postJson('/api/me/password', ['password' => 'senha ficticia', 'password_confirmation' => 'senha ficticia'])
            ->assertOk()->assertJsonPath('data.must_change_password', false);
        $this->getJson('/api/spaces')->assertOk()->assertJsonCount(2, 'data');
        $this->postJson('/api/me/password', ['password' => 'outra senha', 'password_confirmation' => 'outra senha'])->assertConflict();

        // Depois disso, o dono não consegue mais trocar a senha nem entrar.
        $this->app['auth']->forgetGuards();
        $this->actingAs($this->owner)->postJson("/api/access/users/{$id}/password")->assertConflict();
        $this->assertTrue(Hash::check('senha ficticia', User::findOrFail($id)->password));
    }

    public function test_expired_temporary_password_is_refused_and_can_be_renewed(): void
    {
        [$id, $old] = $this->invite();
        $this->travel(8)->days();
        $this->postJson('/api/auth/login', ['email' => 'amigo@example.com', 'password' => $old, 'device_name' => 'teste'])
            ->assertJsonValidationErrors('email');

        $new = $this->postJson("/api/access/users/{$id}/password")->assertOk()->json('temporary_password');
        $this->assertNotSame($old, $new);
        $this->login($new);
    }

    public function test_list_shows_access_only(): void
    {
        [, $temporary] = $this->invite();
        $this->login($temporary);

        $people = $this->actingAs($this->owner)->getJson('/api/access/users')->assertOk()
            ->assertJsonCount(2, 'data')->assertJsonPath('data.0.is_owner', true)->json('data');
        $this->assertNotNull($people[1]['last_login_at']);
        $this->assertSame(
            ['id', 'name', 'email', 'is_owner', 'pending', 'password_expires_at', 'last_login_at', 'last_seen_at'],
            array_keys($people[1]),
        );
        $this->postJson('/api/access/users', ['name' => 'Amigo', 'email' => 'AMIGO@example.com'])->assertJsonValidationErrors('email');
    }

    public function test_command_defines_a_single_owner(): void
    {
        $other = User::factory()->create();
        $this->artisan('user:owner', ['email' => strtoupper($other->email)])->assertSuccessful();
        $this->assertSame([$other->id], User::where('is_owner', true)->pluck('id')->all());
        $this->artisan('user:owner', ['email' => 'ninguem@example.com'])->assertFailed();
    }
}
