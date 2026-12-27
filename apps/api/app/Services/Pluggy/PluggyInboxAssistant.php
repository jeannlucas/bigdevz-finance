<?php

namespace App\Services\Pluggy;

use App\Domain\Receivables\Money;
use App\Models\Account;
use App\Models\AccountMovement;
use App\Models\PluggyAccountLink;
use App\Models\PluggyImportedTransaction;
use App\Models\ReconciledTransaction;
use App\Models\Space;
use App\Services\Reconciliation\NormalizedBankTransaction;
use App\Services\Reconciliation\ReconciliationMatcherService;
use Illuminate\Support\Collection;

/** Monta o que ajuda a pessoa a decidir cada movimento vindo do banco. */
class PluggyInboxAssistant
{
    private const DUPLICATE_WINDOW_DAYS = 3;

    public function __construct(private readonly ReconciliationMatcherService $matcher) {}

    /**
     * @param  Collection<int, PluggyImportedTransaction>  $transactions
     * @return array<int, array<string, mixed>>
     */
    public function present(Space $space, Collection $transactions): array
    {
        $open = $transactions->filter(fn (PluggyImportedTransaction $tx): bool => $tx->account_id !== null && $tx->isEligibleForSettlement());
        $duplicates = $this->duplicates($open);
        $matches = $this->matches($space, $open->reject(fn (PluggyImportedTransaction $tx): bool => isset($duplicates[$tx->id])));

        return $transactions->map(fn (PluggyImportedTransaction $tx): array => [
            ...$tx->toArray(),
            'counterparty_name' => $tx->counterpartyName(),
            'payment_method' => $tx->paymentMethod(),
            'suggestion' => $duplicates[$tx->id] ?? $matches[$tx->id] ?? null,
        ])->values()->all();
    }

    /**
     * Contas ligadas ao banco: saldo de cada lado e quanto falta conferir.
     * Conta desconectada continua na lista enquanto tiver movimento na fila.
     *
     * @return array<int, array<string, mixed>>
     */
    public function balances(Space $space): array
    {
        $links = PluggyAccountLink::query()
            ->where('space_id', $space->id)
            ->where('is_active', true)
            ->whereNotNull('account_id')
            ->whereHas('item', fn ($query) => $query->whereNull('revoked_at'))
            ->orderBy('id')
            ->get()
            ->keyBy('account_id');
        $counts = PluggyImportedTransaction::where('space_id', $space->id)->toCheck()
            ->groupBy('account_id')
            ->selectRaw('account_id, count(*) as total')
            ->pluck('total', 'account_id');

        return $space->accounts()
            ->whereIn('id', $links->keys()->merge($counts->keys())->unique())
            ->orderBy('id')
            ->get()
            ->map(fn (Account $account): array => [
                'account_id' => $account->id,
                'account_name' => $account->name,
                'to_check_count' => (int) ($counts[$account->id] ?? 0),
                'bank_cents' => $links->get($account->id)?->external_balance_cents,
                'finance_cents' => $account->balanceCents(),
                'bank_balance_at' => $links->get($account->id)?->external_balance_at?->toIso8601String(),
            ])
            ->all();
    }

    /**
     * Lançamentos já feitos à mão, na mesma conta e com o mesmo valor. Cada um
     * serve a um único movimento do banco.
     *
     * @param  Collection<int, PluggyImportedTransaction>  $transactions
     * @return array<int, array<string, mixed>>
     */
    private function duplicates(Collection $transactions): array
    {
        if ($transactions->isEmpty()) {
            return [];
        }

        $signed = fn (PluggyImportedTransaction $tx): int => $tx->type === 'credit' ? $tx->amount_cents : -$tx->amount_cents;
        $movements = AccountMovement::query()
            ->whereIn('account_id', $transactions->pluck('account_id')->unique())
            ->whereIn('amount_cents', $transactions->map($signed)->unique())
            ->whereBetween('effective_date', [
                $transactions->min('posted_at')->copy()->subDays(self::DUPLICATE_WINDOW_DAYS)->toDateString(),
                $transactions->max('posted_at')->copy()->addDays(self::DUPLICATE_WINDOW_DAYS)->toDateString(),
            ])
            ->whereNotIn('id', ReconciledTransaction::query()->whereNotNull('account_movement_id')->select('account_movement_id'))
            ->with(['payment.payable', 'receipt.installment.agreement', 'transfer'])
            ->orderBy('id')
            ->get();

        $found = [];
        foreach ($transactions as $tx) {
            $movement = $movements
                ->filter(fn (AccountMovement $movement): bool => $movement->account_id === $tx->account_id
                    && $movement->amount_cents === $signed($tx)
                    && abs($movement->effective_date->diffInDays($tx->posted_at)) <= self::DUPLICATE_WINDOW_DAYS)
                ->sortBy(fn (AccountMovement $movement): float => abs($movement->effective_date->diffInDays($tx->posted_at)))
                ->first();
            if ($movement === null) {
                continue;
            }

            $movements = $movements->reject(fn (AccountMovement $other): bool => $other->id === $movement->id);
            $found[$tx->id] = [
                'type' => 'movement',
                'id' => $movement->id,
                'title' => $this->movementTitle($movement),
                'amount' => Money::fromCents(abs($movement->amount_cents)),
                'due_date' => $movement->effective_date->toDateString(),
            ];
        }

        return $found;
    }

    private function movementTitle(AccountMovement $movement): string
    {
        return $movement->payment?->payable?->description
            ?? $movement->receipt?->installment?->agreement?->description
            ?? ($movement->transfer_id !== null ? 'Transferência' : 'Lançamento');
    }

    /**
     * @param  Collection<int, PluggyImportedTransaction>  $transactions
     * @return array<int, array<string, mixed>>
     */
    private function matches(Space $space, Collection $transactions): array
    {
        if ($transactions->isEmpty()) {
            return [];
        }

        /** @var Account $account Exigida pela assinatura; aqui os movimentos ainda não foram conciliados. */
        $account = Account::query()->where('space_id', $space->id)->findOrFail($transactions->first()->account_id);
        $preview = $this->matcher->suggestMatches($space, $account, $transactions->map(
            fn (PluggyImportedTransaction $tx): NormalizedBankTransaction => new NormalizedBankTransaction(
                "pluggy-{$tx->id}", $tx->type, $tx->amount_cents, $tx->posted_at->toDateString(), (string) $tx->description,
            ),
        )->values()->all());

        $found = [];
        foreach ($preview['transactions'] as $row) {
            if ($row['suggested_match'] !== null) {
                $found[(int) substr($row['fitid'], strlen('pluggy-'))] = $row['suggested_match'];
            }
        }

        return $found;
    }
}
