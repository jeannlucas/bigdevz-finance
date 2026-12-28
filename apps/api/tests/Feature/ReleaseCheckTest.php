<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class ReleaseCheckTest extends TestCase
{
    use RefreshDatabase;

    public function test_release_check_signs_in_and_leaves_nothing_behind(): void
    {
        $users = User::query()->count();
        $this->artisan('release:check')->assertSuccessful();
        $this->assertSame($users, User::query()->count());
        $this->assertDatabaseMissing('personal_access_tokens', ['name' => 'release-check']);
    }

    /** Caso da v2.4.0: configuração antiga em cache fazia a sessão nascer vencida. */
    public function test_release_check_fails_with_stale_configuration(): void
    {
        config(['finance.session' => null]);
        $this->artisan('release:check')
            ->expectsOutputToContain('Configuração desatualizada.')
            ->expectsOutputToContain('Sessão recusada em /api/me (401).')
            ->assertFailed();
    }
}
