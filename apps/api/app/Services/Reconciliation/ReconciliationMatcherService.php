<?php

namespace App\Services\Reconciliation;

use App\Domain\Receivables\Money;
use App\Models\Account;
use App\Models\Installment;
use App\Models\Payable;
use App\Models\ReconciledTransaction;
use App\Models\Space;
use Carbon\Carbon;

class ReconciliationMatcherService
{
    /**
     * @param  array<int, NormalizedBankTransaction>  $transactions
     * @return array{
     *     already_reconciled_count: int,
     *     transactions: array<int, array<string, mixed>>
     * }
     */
    public function suggestMatches(Space $space, Account $account, array $transactions): array
    {
        $externalIds = collect($transactions)
            ->map(fn (NormalizedBankTransaction $tx) => $tx->externalId)
            ->filter()
            ->values();

        $alreadyReconciled = ReconciledTransaction::query()
            ->where('space_id', $space->id)
            ->where('account_id', $account->id)
            ->whereIn('fitid', $externalIds)
            ->pluck('fitid')
            ->flip()
            ->all();

        $openPayables = Payable::query()
            ->where('space_id', $space->id)
            ->whereNotNull('amount_cents')
            ->whereRaw('paid_cents < amount_cents')
            ->whereNull('cancelled_at')
            ->with('category:id,name')
            ->get();

        $openInstallments = Installment::query()
            ->where('space_id', $space->id)
            ->whereRaw('received_cents < amount_cents')
            ->whereHas('agreement', fn ($q) => $q->whereNull('cancelled_at'))
            ->with('agreement:id,description,category_id')
            ->get();

        $preview = [];

        foreach ($transactions as $tx) {
            $isReconciled = isset($alreadyReconciled[$tx->externalId]);
            $suggested = null;

            if (! $isReconciled) {
                $txDate = Carbon::parse($tx->postedAt);

                if ($tx->type === 'debit') {
                    $matchPayable = $openPayables->filter(function (Payable $p) use ($tx, $txDate) {
                        if ($p->remainingCents() !== $tx->amountCents) {
                            return false;
                        }
                        $dueDate = Carbon::parse($p->due_date);

                        return abs($dueDate->diffInDays($txDate)) <= 7;
                    })->sortBy(fn (Payable $p) => abs(Carbon::parse($p->due_date)->diffInDays($txDate)))->first();

                    if ($matchPayable !== null) {
                        // Uma conta é sugerida para um único movimento.
                        $openPayables = $openPayables->reject(fn (Payable $p) => $p->id === $matchPayable->id);
                        $suggested = [
                            'type' => 'payable',
                            'id' => $matchPayable->id,
                            'title' => $matchPayable->description,
                            'amount' => Money::fromCents($matchPayable->remainingCents() ?? 0),
                            'due_date' => $matchPayable->due_date->toDateString(),
                            'confidence' => 'high',
                        ];
                    }
                } else {
                    $matchInstallment = $openInstallments->filter(function (Installment $inst) use ($tx, $txDate) {
                        if ($inst->remainingCents() !== $tx->amountCents) {
                            return false;
                        }
                        $dueDate = Carbon::parse($inst->due_date);

                        return abs($dueDate->diffInDays($txDate)) <= 7;
                    })->sortBy(fn (Installment $inst) => abs(Carbon::parse($inst->due_date)->diffInDays($txDate)))->first();

                    if ($matchInstallment !== null) {
                        $openInstallments = $openInstallments->reject(fn (Installment $inst) => $inst->id === $matchInstallment->id);
                        $suggested = [
                            'type' => 'installment',
                            'id' => $matchInstallment->id,
                            'title' => $matchInstallment->agreement->description.' (Parc. '.$matchInstallment->number.')',
                            'amount' => Money::fromCents($matchInstallment->remainingCents()),
                            'due_date' => $matchInstallment->due_date->toDateString(),
                            'confidence' => 'high',
                        ];
                    }
                }
            }

            $preview[] = [
                'fitid' => $tx->externalId,
                'type' => $tx->type,
                'amount_cents' => $tx->amountCents,
                'amount' => Money::fromCents($tx->amountCents),
                'posted_at' => $tx->postedAt,
                'memo' => $tx->memo,
                'already_reconciled' => $isReconciled,
                'suggested_match' => $suggested,
            ];
        }

        return [
            'already_reconciled_count' => count($alreadyReconciled),
            'transactions' => $preview,
        ];
    }
}
