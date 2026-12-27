<?php

namespace App\Services\Alerts;

use App\Actions\Payables\GenerateObligations;
use App\Domain\Receivables\Money;
use App\Models\AlertState;
use App\Models\PluggyImportedTransaction;
use App\Models\PluggyItem;
use App\Models\Space;
use App\Models\User;
use Carbon\Carbon;
use Illuminate\Support\Collection;

/** Avisos do sininho. As notificações no aparelho partem da mesma lista. */
class SpaceAlerts
{
    /**
     * Avisos do espaço para a pessoa, com o que ela já leu ou dispensou.
     *
     * @return list<array<string, mixed>>
     */
    public function forUser(Space $space, User $user): array
    {
        $today = GenerateObligations::today();
        $states = AlertState::where('user_id', $user->id)
            ->where('space_id', $space->id)
            ->get()
            ->keyBy('alert_key');

        $alerts = [];

        // 1. Contas a pagar vencidas ou que vencem hoje
        $duePayables = $space->payables()
            ->whereNull('cancelled_at')
            ->whereNotNull('amount_cents')
            ->whereColumn('paid_cents', '<', 'amount_cents')
            ->where('due_date', '<=', $today)
            ->orderBy('due_date')
            ->get();

        foreach ($duePayables as $payable) {
            $dueToday = $payable->due_date->toDateString() === $today;
            // Chave própria: dispensar o aviso de hoje não esconde o atraso de amanhã.
            $key = "payable:{$payable->id}".($dueToday ? ':today' : '');
            $state = $states->get($key);
            $remaining = $payable->remainingCents() ?? 0;

            $alerts[] = [
                'key' => $key,
                'target_id' => $payable->id,
                'type' => $dueToday ? 'payable_due_today' : 'payable_overdue',
                'name' => $payable->description,
                'title' => ($dueToday ? 'Conta a pagar vence hoje: ' : 'Conta a pagar vencida: ').$payable->description,
                'description' => ($dueToday ? 'Vence hoje' : "Venceu em {$payable->due_date->format('d/m/Y')}").'. Restante: '.Money::fromCents($remaining),
                'due_date' => $payable->due_date->toDateString(),
                'amount' => Money::fromCents($remaining),
                'amount_cents' => $remaining,
                'is_critical' => ! $dueToday,
                'is_read' => $state?->isRead() ?? false,
                'is_dismissed' => $state?->isDismissed() ?? false,
                'read_at' => $state?->read_at?->toIso8601String(),
                'dismissed_at' => $state?->dismissed_at?->toIso8601String(),
            ];
        }

        // 2. Contas a receber (parcelas) vencidas ou que vencem hoje
        $dueInstallments = $space->installments()
            ->with('agreement')
            ->whereHas('agreement', fn ($query) => $query->whereNull('cancelled_at'))
            ->whereColumn('received_cents', '<', 'amount_cents')
            ->where('due_date', '<=', $today)
            ->orderBy('due_date')
            ->get();

        foreach ($dueInstallments as $installment) {
            $dueToday = $installment->due_date->toDateString() === $today;
            $key = "installment:{$installment->id}".($dueToday ? ':today' : '');
            $state = $states->get($key);
            $remaining = $installment->remainingCents() ?? 0;

            $alerts[] = [
                'key' => $key,
                'target_id' => $installment->id,
                'agreement_id' => $installment->agreement_id,
                'type' => $dueToday ? 'installment_due_today' : 'installment_overdue',
                'name' => $installment->agreement?->description ?? 'Parcela',
                'title' => ($dueToday ? 'Conta a receber vence hoje: ' : 'Conta a receber vencida: ').($installment->agreement?->description ?? 'Parcela'),
                'description' => ($dueToday ? 'Vence hoje' : "Venceu em {$installment->due_date->format('d/m/Y')}").'. Restante: '.Money::fromCents($remaining),
                'due_date' => $installment->due_date->toDateString(),
                'amount' => Money::fromCents($remaining),
                'amount_cents' => $remaining,
                'is_critical' => ! $dueToday,
                'is_read' => $state?->isRead() ?? false,
                'is_dismissed' => $state?->isDismissed() ?? false,
                'read_at' => $state?->read_at?->toIso8601String(),
                'dismissed_at' => $state?->dismissed_at?->toIso8601String(),
            ];
        }

        // 3. Faturas de cartão e recorrências variáveis aguardando valor, só
        // até 30 dias: as ocorrências são geradas até 12 meses à frente.
        $until = Carbon::parse($today)->addDays(30)->toDateString();
        $awaitingPayables = $space->payables()
            ->whereNull('cancelled_at')
            ->whereNull('amount_cents')
            ->where('due_date', '<=', $until)
            ->orderBy('due_date')
            ->get();

        foreach ($awaitingPayables as $payable) {
            $key = "payable:{$payable->id}";
            $state = $states->get($key);

            $alerts[] = [
                'key' => $key,
                'target_id' => $payable->id,
                'type' => 'awaiting_amount',
                'name' => $payable->description,
                'title' => 'Aguardando valor: '.$payable->description,
                'description' => "Vencimento previsto para {$payable->due_date->format('d/m/Y')}.",
                'due_date' => $payable->due_date->toDateString(),
                'amount' => $payable->estimated_amount_cents ? Money::fromCents($payable->estimated_amount_cents) : null,
                'amount_cents' => $payable->estimated_amount_cents,
                'is_critical' => false,
                'is_read' => $state?->isRead() ?? false,
                'is_dismissed' => $state?->isDismissed() ?? false,
                'read_at' => $state?->read_at?->toIso8601String(),
                'dismissed_at' => $state?->dismissed_at?->toIso8601String(),
            ];
        }

        return [...$alerts, ...$this->bankAlerts($space, $user, $states)];
    }

    /**
     * Movimentos do banco para conferir e conexões que precisam de atenção.
     *
     * @param  Collection<string, AlertState>  $states
     * @return list<array<string, mixed>>
     */
    private function bankAlerts(Space $space, User $user, Collection $states): array
    {
        if (! (bool) config('pluggy.enabled', false) || ! $space->canCheckBank($user)) {
            return [];
        }

        $alerts = [];
        $pending = PluggyImportedTransaction::where('space_id', $space->id)->toCheck();
        $count = (clone $pending)->count();
        if ($count > 0) {
            // A chave muda quando chega algo novo: dispensar só vale para o que já estava lá.
            $latest = (int) $pending->max('id');
            $alerts[] = $this->bankAlert(
                "bank_to_check:{$latest}",
                $latest,
                'bank_to_check',
                $count === 1 ? '1 movimento do banco para conferir' : "{$count} movimentos do banco para conferir",
                'Confira para o saldo do Finance bater com o do banco.',
                false,
                $states,
            );
        }

        $items = PluggyItem::where('user_id', $user->id)
            ->whereHas('accountLinks', fn ($query) => $query->where('space_id', $space->id)->where('is_active', true))
            ->get();
        foreach ($items as $item) {
            $problem = $item->problem();
            if ($problem === null) {
                continue;
            }
            $bank = $item->institution_name ?? 'Banco conectado';
            $alerts[] = $this->bankAlert(
                "bank_connection:{$item->id}:{$item->problemKey($problem)}",
                $item->id,
                'bank_connection',
                $bank,
                match ($problem) {
                    PluggyItem::PROBLEM_EXPIRED => 'A autorização venceu. Reconecte para voltar a atualizar.',
                    PluggyItem::PROBLEM_EXPIRING => "A autorização vence em {$item->consent_expires_at?->timezone(config('finance.timezone'))->format('d/m/Y')}.",
                    default => 'Não está atualizando há mais de um dia.',
                },
                $problem !== PluggyItem::PROBLEM_EXPIRING,
                $states,
            );
        }

        return $alerts;
    }

    /**
     * @param  Collection<string, AlertState>  $states
     * @return array<string, mixed>
     */
    private function bankAlert(string $key, int $targetId, string $type, string $name, string $description, bool $critical, Collection $states): array
    {
        $state = $states->get($key);

        return [
            'key' => $key,
            'target_id' => $targetId,
            'type' => $type,
            'name' => $name,
            'title' => $name,
            'description' => $description,
            'due_date' => null,
            'amount' => null,
            'amount_cents' => null,
            'is_critical' => $critical,
            'is_read' => $state?->isRead() ?? false,
            'is_dismissed' => $state?->isDismissed() ?? false,
            'read_at' => $state?->read_at?->toIso8601String(),
            'dismissed_at' => $state?->dismissed_at?->toIso8601String(),
        ];
    }
}
