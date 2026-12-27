<?php

namespace App\Services\Push;

use App\Actions\Payables\GenerateObligations;
use App\Models\PluggyImportedTransaction;
use App\Models\PluggyItem;
use App\Models\PushPreference;
use App\Models\PushSubscription;
use App\Models\Space;
use App\Models\User;
use App\Services\Alerts\SpaceAlerts;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;
use Throwable;

/**
 * Decide o que avisar a cada pessoa. No máximo um aviso por execução, para não
 * chegar tudo junto; o seguinte sai na próxima hora.
 */
class PushReminders
{
    public function __construct(
        private readonly SpaceAlerts $alerts,
        private readonly PushNotifier $notifier,
    ) {}

    /** @return int avisos enviados */
    public function run(): int
    {
        $sent = 0;
        $users = User::whereIn('id', PushSubscription::query()->select('user_id'))->with('spaces')->get();
        foreach ($users as $user) {
            try {
                $sent += $this->remind($user) ? 1 : 0;
            } catch (Throwable $error) {
                Log::warning('push: falha ao montar o aviso', ['user_id' => $user->id, 'error' => $error::class]);
            }
        }

        return $sent;
    }

    private function remind(User $user): bool
    {
        $preferences = PushPreference::of($user);

        return ($preferences->due && $this->remindDue($user))
            || ($preferences->bank_connection && $this->remindConnection($user))
            || ($preferences->bank && $this->remindBank($user));
    }

    /** Resumo do dia: o que vence hoje e o que está atrasado. */
    private function remindDue(User $user): bool
    {
        $key = 'due:'.GenerateObligations::today();
        if ($this->alreadySent($user, $key)) {
            return false;
        }

        $today = 0;
        $late = 0;
        $todaySpaceId = null;
        $lateSpaceId = null;
        foreach ($user->spaces as $space) {
            foreach ($this->alerts->forUser($space, $user) as $alert) {
                $isToday = str_ends_with($alert['type'], '_due_today');
                $isLate = str_ends_with($alert['type'], '_overdue');
                if ($alert['is_dismissed'] || (! $isToday && ! $isLate)) {
                    continue;
                }
                if ($isToday) {
                    $today++;
                    $todaySpaceId ??= $space->id;
                } else {
                    $late++;
                    $lateSpaceId ??= $space->id;
                }
            }
        }
        if ($today + $late === 0) {
            return false;
        }

        $lateText = $late === 1 ? '1 conta está atrasada' : "{$late} contas estão atrasadas";

        return $this->deliver(
            $user,
            'due',
            $key,
            match (true) {
                $today === 0 => 'Já verificou suas contas hoje?',
                $today === 1 => '1 conta vence hoje',
                default => "{$today} contas vencem hoje",
            },
            match (true) {
                $today === 0 => "{$lateText}. Toque para ver.",
                $late > 0 => "E {$lateText}. Toque para ver.",
                default => 'Que tal já deixar tudo em dia? Toque para ver.',
            },
            // O toque abre o espaço do que o título anuncia.
            $todaySpaceId ?? $lateSpaceId,
        );
    }

    /** Movimentos que chegaram do banco desde o último aviso, uma vez por dia. */
    private function remindBank(User $user): bool
    {
        $key = 'bank:'.GenerateObligations::today();
        if (! (bool) config('pluggy.enabled', false) || $this->alreadySent($user, $key)) {
            return false;
        }

        $since = DB::table('push_deliveries')->where('user_id', $user->id)->where('kind', 'bank')->max('sent_at')
            ?? PushSubscription::where('user_id', $user->id)->min('created_at');
        $spaces = $user->spaces->filter(fn (Space $space) => $space->canCheckBank($user))->pluck('id');
        $new = PluggyImportedTransaction::whereIn('space_id', $spaces)->toCheck()->where('created_at', '>', $since);
        $count = (clone $new)->count();
        if ($count === 0) {
            return false;
        }

        return $this->deliver(
            $user,
            'bank',
            $key,
            'Já conferiu suas contas hoje?',
            $count === 1
                ? 'Chegou 1 movimento novo do banco. Vamos conferir?'
                : "Chegaram {$count} movimentos novos do banco. Vamos conferir?",
            (int) $new->latest('id')->value('space_id'),
        );
    }

    private function remindConnection(User $user): bool
    {
        if (! (bool) config('pluggy.enabled', false)) {
            return false;
        }

        foreach (PluggyItem::where('user_id', $user->id)->whereNull('revoked_at')->get() as $item) {
            $problem = $item->problem();
            if ($problem === null) {
                continue;
            }
            $key = "connection:{$item->id}:{$item->problemKey($problem)}";
            if ($this->alreadySent($user, $key)) {
                continue;
            }

            [$title, $body] = match ($problem) {
                PluggyItem::PROBLEM_EXPIRED => ['Seu banco precisa de uma nova autorização', 'O Finance parou de receber os movimentos. Toque para reconectar.'],
                PluggyItem::PROBLEM_EXPIRING => ['A autorização do banco está para vencer', 'Renove para continuar recebendo os movimentos.'],
                default => ['Seu banco não está atualizando', 'Faz mais de um dia que não chegam movimentos. Toque para ver.'],
            };

            return $this->deliver($user, 'connection', $key, $title, $body, $item->accountLinks()->where('is_active', true)->value('space_id'));
        }

        return false;
    }

    private function alreadySent(User $user, string $key): bool
    {
        return DB::table('push_deliveries')->where('user_id', $user->id)->where('delivery_key', $key)->exists();
    }

    /** Reserva o aviso antes de enviar; se nenhum aparelho receber, libera para tentar de novo. */
    private function deliver(User $user, string $kind, string $key, string $title, string $body, ?int $spaceId): bool
    {
        $row = ['user_id' => $user->id, 'delivery_key' => $key];
        if (DB::table('push_deliveries')->insertOrIgnore([...$row, 'kind' => $kind, 'sent_at' => now()]) === 0) {
            return false;
        }
        if ($this->notifier->send($user, $kind, $title, $body, $spaceId) > 0) {
            return true;
        }
        DB::table('push_deliveries')->where($row)->delete();

        return false;
    }
}
