<?php

namespace Tests\Feature;

use App\Models\AccountMovement;
use App\Models\Agreement;
use App\Models\Category;
use App\Models\Receipt;
use App\Models\ReconciledTransaction;
use App\Models\Space;
use App\Models\User;
use Illuminate\Foundation\Testing\DatabaseTruncation;
use Tests\TestCase;

class OfxConcurrentReconciliationTest extends TestCase
{
    use DatabaseTruncation;

    private function runConcurrentRequests(array $requests): array
    {
        $descriptors = [
            0 => ['pipe', 'r'],
            1 => ['pipe', 'w'],
            2 => ['pipe', 'w'],
        ];

        $processes = [];
        $pipesList = [];

        foreach ($requests as $idx => $req) {
            $payloadJson = json_encode($req['payload'], JSON_THROW_ON_ERROR);
            $script = sprintf(
                'require "vendor/autoload.php";
                $app = require "bootstrap/app.php";
                $app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
                $kernel = $app->make(Illuminate\Contracts\Http\Kernel::class);
                $request = Illuminate\Http\Request::create(%s, "POST", [], [], [], ["HTTP_ACCEPT" => "application/json", "CONTENT_TYPE" => "application/json", "HTTP_AUTHORIZATION" => "Bearer " . %s], %s);
                $response = $kernel->handle($request);
                echo json_encode(["status" => $response->getStatusCode(), "body" => json_decode($response->getContent(), true)]);',
                var_export($req['uri'], true),
                var_export($req['token'], true),
                var_export($payloadJson, true)
            );

            $env = [
                'PATH' => getenv('PATH') ?: '/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin',
                'APP_ENV' => 'testing',
                'DB_CONNECTION' => 'pgsql',
                'DB_HOST' => (string) config('database.connections.pgsql.host'),
                'DB_PORT' => (string) config('database.connections.pgsql.port'),
                'DB_DATABASE' => (string) config('database.connections.pgsql.database'),
                'DB_USERNAME' => (string) config('database.connections.pgsql.username'),
                'DB_PASSWORD' => (string) config('database.connections.pgsql.password'),
            ];

            $proc = proc_open(['php', '-r', $script], $descriptors, $pipes, base_path(), $env);
            $this->assertIsResource($proc);
            fclose($pipes[0]);
            $processes[$idx] = $proc;
            $pipesList[$idx] = $pipes;
        }

        $results = [];
        foreach ($processes as $idx => $proc) {
            $stdout = stream_get_contents($pipesList[$idx][1]);
            $stderr = stream_get_contents($pipesList[$idx][2]);
            fclose($pipesList[$idx][1]);
            fclose($pipesList[$idx][2]);
            $exitCode = proc_close($proc);
            $results[$idx] = [
                'exit_code' => $exitCode,
                'stdout' => $stdout,
                'stderr' => $stderr,
                'decoded' => json_decode(trim($stdout), true),
            ];
        }

        return $results;
    }

    public function test_concurrent_replay_of_same_credit_fitid_produces_single_accounting(): void
    {
        $user = User::factory()->create(['name' => 'Concurrent User']);
        $space = $user->spaces()->where('kind', Space::PJ)->firstOrFail();

        $account = $space->accounts()->create([
            'name' => 'Conta Concorrente',
            'opening_balance_cents' => 10000,
            'opening_balance_date' => '2026-01-01',
        ]);

        $category = Category::create([
            'space_id' => $space->id,
            'name' => 'Receita Concorrente',
            'type' => 'income',
        ]);

        $payload = [
            'account_id' => $account->id,
            'transactions' => [
                [
                    'fitid' => 'FITID-CONC-CRED-001',
                    'amount_cents' => 5000,
                    'type' => 'credit',
                    'posted_at' => '2026-11-10',
                    'memo' => 'PIX CONCORRENTE',
                    'action' => 'new_movement',
                    'category_id' => $category->id,
                ],
            ],
        ];

        $uri = "/api/spaces/{$space->id}/ofx/reconcile";

        $token = $user->createToken('concurrent-test')->plainTextToken;

        $results = $this->runConcurrentRequests([
            ['token' => $token, 'uri' => $uri, 'payload' => $payload],
            ['token' => $token, 'uri' => $uri, 'payload' => $payload],
        ]);

        $statuses = array_map(fn ($r) => $r['decoded']['status'] ?? $r['exit_code'], $results);
        $this->assertContains(200, $statuses, json_encode($results));

        // Invariante principal: exatamente 1 contabilização no PostgreSQL
        $this->assertSame(15000, $account->fresh()->balanceCents());
        $this->assertSame(1, Agreement::where('space_id', $space->id)->count());
        $this->assertSame(1, Receipt::where('space_id', $space->id)->count());
        $this->assertSame(1, AccountMovement::where('account_id', $account->id)->count());
        $this->assertSame(1, ReconciledTransaction::where('space_id', $space->id)->count());
    }

    public function test_concurrent_same_fitid_across_distinct_accounts_succeeds_for_both(): void
    {
        $user = User::factory()->create(['name' => 'Concurrent Multi Account']);
        $space = $user->spaces()->where('kind', Space::PJ)->firstOrFail();

        $accountA = $space->accounts()->create([
            'name' => 'Conta A',
            'opening_balance_cents' => 10000,
            'opening_balance_date' => '2026-01-01',
        ]);

        $accountB = $space->accounts()->create([
            'name' => 'Conta B',
            'opening_balance_cents' => 20000,
            'opening_balance_date' => '2026-01-01',
        ]);

        $category = Category::create([
            'space_id' => $space->id,
            'name' => 'Receita Multi',
            'type' => 'income',
        ]);

        $uri = "/api/spaces/{$space->id}/ofx/reconcile";

        $token = $user->createToken('concurrent-multi')->plainTextToken;

        $results = $this->runConcurrentRequests([
            [
                'token' => $token,
                'uri' => $uri,
                'payload' => [
                    'account_id' => $accountA->id,
                    'transactions' => [[
                        'fitid' => 'FITID-SHARED-001',
                        'amount_cents' => 3000,
                        'type' => 'credit',
                        'posted_at' => '2026-11-10',
                        'action' => 'new_movement',
                        'category_id' => $category->id,
                    ]],
                ],
            ],
            [
                'token' => $token,
                'uri' => $uri,
                'payload' => [
                    'account_id' => $accountB->id,
                    'transactions' => [[
                        'fitid' => 'FITID-SHARED-001',
                        'amount_cents' => 4000,
                        'type' => 'credit',
                        'posted_at' => '2026-11-10',
                        'action' => 'new_movement',
                        'category_id' => $category->id,
                    ]],
                ],
            ],
        ]);

        $this->assertSame(200, $results[0]['decoded']['status'] ?? null);
        $this->assertSame(200, $results[1]['decoded']['status'] ?? null);

        $this->assertSame(13000, $accountA->fresh()->balanceCents());
        $this->assertSame(24000, $accountB->fresh()->balanceCents());
        $this->assertSame(2, ReconciledTransaction::where('space_id', $space->id)->count());
    }
}
