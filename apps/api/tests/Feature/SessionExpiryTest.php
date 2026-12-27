<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class SessionExpiryTest extends TestCase
{
    use RefreshDatabase;

    private function login(array $extra = []): string
    {
        $user = User::factory()->create(['password' => 'senha ficticia']);

        return $this->postJson('/api/auth/login', [
            'email' => $user->email, 'password' => 'senha ficticia', 'device_name' => 'teste', ...$extra,
        ])->assertOk()->json('token');
    }

    private function me(string $token): int
    {
        $this->app['auth']->forgetGuards();

        return $this->withToken($token)->getJson('/api/me')->status();
    }

    public function test_browser_session_expires_only_without_use(): void
    {
        $token = $this->login();
        foreach (range(1, 3) as $_) {
            $this->travel(30)->minutes();
            $this->assertSame(200, $this->me($token));
        }
        $this->travel(36)->minutes();
        $this->assertSame(401, $this->me($token));
        $this->assertSame(401, $this->me($token));
    }

    public function test_installed_app_stays_for_thirty_days_without_use(): void
    {
        $token = $this->login(['persistent' => true]);
        $this->travel(29)->days();
        $this->assertSame(200, $this->me($token));
        $this->travel(31)->days();
        $this->assertSame(401, $this->me($token));
    }

    public function test_responses_carry_security_headers(): void
    {
        $this->getJson('/api/up')->assertOk()
            ->assertHeader('X-Content-Type-Options', 'nosniff')
            ->assertHeader('X-Frame-Options', 'DENY')
            ->assertHeader('Referrer-Policy', 'no-referrer');
    }
}
