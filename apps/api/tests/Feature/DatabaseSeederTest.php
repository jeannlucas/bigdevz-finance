<?php

namespace Tests\Feature;

use App\Models\Space;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class DatabaseSeederTest extends TestCase
{
    use DatabaseTransactions;

    public function test_demo_seed_completes_and_can_run_again(): void
    {
        $this->seed(DatabaseSeeder::class);
        $this->seed(DatabaseSeeder::class);

        $user = User::query()->where('email', DatabaseSeeder::EMAIL)->sole();
        foreach ([Space::PF, Space::PJ] as $kind) {
            $space = $user->spaces()->where('kind', $kind)->sole();
            $this->assertSame(6, $space->payables()->count());
            $this->assertSame(2, $space->payables()->where('paid_cents', '>', 0)->count());
        }
    }

    public function test_received_filter_includes_contract_with_one_received_installment(): void
    {
        $this->seed(DatabaseSeeder::class);
        $user = User::query()->where('email', DatabaseSeeder::EMAIL)->sole();
        $space = $user->spaces()->where('kind', Space::PF)->sole();
        Sanctum::actingAs($user);

        $items = $this->getJson("/api/spaces/{$space->id}/agreements?status=paid")->assertOk()->json('data');

        $this->assertSame(['CONSULTORIA TÉCNICA DE SOFTWARE'], array_column($items, 'description'));
    }
}
