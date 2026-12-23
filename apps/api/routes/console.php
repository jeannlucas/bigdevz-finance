<?php

use App\Actions\Payables\GenerateObligations;
use App\Jobs\SyncPluggyItemJob;
use App\Models\PluggyItem;
use App\Models\User;
use Illuminate\Foundation\Inspiring;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Schedule;
use Illuminate\Support\Str;

Artisan::command('inspire', function () {
    $this->comment(Inspiring::quote());
})->purpose('Display an inspiring quote');

// A pagar: ocorrências de recorrências e faturas de cartões até o horizonte
// (mês atual + 12). Idempotente; o serviço `scheduler` do Compose executa
// `schedule:work`. Log só com contagens, sem dados financeiros.
Artisan::command('payables:generate', function (GenerateObligations $generate) {
    $created = $generate->all();
    Log::info('payables:generate', $created + ['horizon' => GenerateObligations::horizon()]);
    $this->info("payables:generate: {$created['occurrences']} ocorrências e {$created['bills']} faturas criadas até ".GenerateObligations::horizon().'.');
})->purpose('Gera ocorrências recorrentes e faturas de cartão até o horizonte');

// Saída (só contagens e horizonte) em storage/logs/payables-generate.log.
Schedule::command('payables:generate')->hourly()->withoutOverlapping()
    ->appendOutputTo(storage_path('logs/payables-generate.log'));

Artisan::command('pluggy:sync-scheduled', function () {
    if (! (bool) config('pluggy.enabled', false)) {
        $this->info('pluggy:sync-scheduled: integração desabilitada.');

        return;
    }

    $intervalHours = max(1, (int) config('pluggy.sync_interval_hours', 6));
    $cutoff = now()->subHours($intervalHours);

    $items = PluggyItem::query()
        ->whereNull('revoked_at')
        ->whereHas('connection', fn ($q) => $q->whereNull('revoked_at'))
        ->where(function ($q) use ($cutoff): void {
            $q->whereNull('last_sync_finished_at')
                ->orWhere('last_sync_finished_at', '<=', $cutoff);
        })
        ->get();

    foreach ($items as $item) {
        SyncPluggyItemJob::dispatch($item->id, 'scheduled');
    }

    $this->info("pluggy:sync-scheduled: {$items->count()} item(ns) enfileirado(s).");
})->purpose('Enfileira sincronizações agendadas do Meu Pluggy BYOC');

Schedule::command('pluggy:sync-scheduled')->hourly()->withoutOverlapping()
    ->appendOutputTo(storage_path('logs/pluggy-sync-scheduled.log'));

Artisan::command('user:create {email} {--name=} {--password=}', function () {
    $email = mb_strtolower(trim($this->argument('email')));
    $name = trim($this->option('name') ?: 'Usuário');
    $password = $this->option('password');
    $generated = false;
    if (! $password) {
        $password = Str::random(16);
        $generated = true;
    }

    $user = User::query()->where('email', $email)->first();
    if ($user) {
        if ($this->option('name')) {
            $user->name = $name;
        }
        if ($this->option('password')) {
            $user->password = $password;
        }
        $user->save();
        $this->info("Usuário {$user->email} pronto (ID: {$user->id}).");
    } else {
        $user = User::query()->create([
            'email' => $email,
            'name' => $name,
            'password' => $password,
            'email_verified_at' => now(),
        ]);
        $this->info("Usuário {$user->email} criado (ID: {$user->id}).");
    }

    if ($generated) {
        $this->warn("Senha gerada: {$password}");
    } else {
        $this->info('Senha definida.');
    }
})->purpose('Cria ou atualiza um usuário com seus espaços PF/PJ');
