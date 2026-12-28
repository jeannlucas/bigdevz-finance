<?php

namespace App\Console\Commands;

use App\Models\User;
use Illuminate\Console\Command;
use Illuminate\Contracts\Http\Kernel;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Minishlink\WebPush\WebPush;
use Symfony\Component\HttpFoundation\Response;

/**
 * Confere a release publicada: bibliotecas, configuração e entrada no app.
 * O usuário fictício existe só dentro da transação, sempre desfeita.
 */
class CheckRelease extends Command
{
    protected $signature = 'release:check';

    protected $description = 'Confere bibliotecas, configuração e entrada após publicar';

    public function handle(Kernel $kernel): int
    {
        $failures = [];
        if (! class_exists(WebPush::class)) {
            $failures[] = 'Bibliotecas desatualizadas.';
        }
        if (! config('finance.session.browser_idle_minutes') || ! config('finance.session.app_idle_minutes')) {
            $failures[] = 'Configuração desatualizada.';
        }

        DB::beginTransaction();
        try {
            $failures = [...$failures, ...$this->signIn($kernel)];
        } finally {
            DB::rollBack();
        }

        foreach ($failures as $failure) {
            $this->error($failure);
        }
        if ($failures !== []) {
            return self::FAILURE;
        }
        $this->info('Release conferida: bibliotecas, configuração e entrada.');

        return self::SUCCESS;
    }

    /** @return list<string> */
    private function signIn(Kernel $kernel): array
    {
        $email = 'release-'.Str::lower(Str::random(20)).'@example.invalid';
        $password = Str::random(32);
        User::query()->create(['name' => 'Conferência', 'email' => $email, 'password' => $password]);

        $login = $this->request($kernel, 'POST', '/api/auth/login', [
            'email' => $email, 'password' => $password, 'device_name' => 'release-check',
        ]);
        $token = json_decode((string) $login->getContent(), true)['token'] ?? null;
        if ($login->getStatusCode() !== 200 || ! is_string($token)) {
            return ["Entrada recusada ({$login->getStatusCode()})."];
        }

        $failures = [];
        foreach (['/api/me', '/api/spaces'] as $path) {
            $status = $this->request($kernel, 'GET', $path, [], $token)->getStatusCode();
            if ($status !== 200) {
                $failures[] = "Sessão recusada em {$path} ({$status}).";
            }
        }

        return $failures;
    }

    private function request(Kernel $kernel, string $method, string $path, array $data = [], ?string $token = null): Response
    {
        Auth::forgetGuards();
        $request = Request::create($path, $method, $data);
        $request->headers->set('Accept', 'application/json');
        if ($token !== null) {
            $request->headers->set('Authorization', "Bearer {$token}");
        }

        return $kernel->handle($request);
    }
}
