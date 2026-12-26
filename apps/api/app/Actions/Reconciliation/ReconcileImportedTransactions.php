<?php

namespace App\Actions\Reconciliation;

use App\Actions\Payables\PayPayable;
use App\Actions\Receivables\ReceiveInstallment;
use App\Models\Account;
use App\Models\AccountMovement;
use App\Models\Category;
use App\Models\Installment;
use App\Models\Payable;
use App\Models\ReconciledTransaction;
use App\Models\Space;
use App\Models\User;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

class ReconcileImportedTransactions
{
    public function __construct(
        private readonly PayPayable $payPayable,
        private readonly ReceiveInstallment $receiveInstallment,
    ) {}

    /**
     * @param  array<int, array<string, mixed>>  $items
     * @return array{reconciled_count: int, ignored_count: int}
     */
    public function handle(
        User $user,
        Space $space,
        Account $account,
        array $items,
        string $idempotencyPrefix = 'ofx',
    ): array {
        $reconciledCount = 0;
        $ignoredCount = 0;
        $processedInRequest = [];

        DB::transaction(function () use ($user, $space, $account, $items, $idempotencyPrefix, &$reconciledCount, &$ignoredCount, &$processedInRequest) {
            foreach ($items as $txData) {
                $fitid = trim((string) $txData['fitid']);

                if (isset($processedInRequest[$fitid])) {
                    continue;
                }
                $processedInRequest[$fitid] = true;

                $exists = ReconciledTransaction::query()
                    ->where('space_id', $space->id)
                    ->where('account_id', $account->id)
                    ->where('fitid', $fitid)
                    ->lockForUpdate()
                    ->exists();

                if ($exists) {
                    continue;
                }

                $action = $txData['action'];
                $amountCents = (int) $txData['amount_cents'];
                $postedAt = $txData['posted_at'];
                $memo = $txData['memo'] ?? '';

                $space->ensureDateNotClosed($postedAt, 'conciliação bancária');

                if ($action === 'ignore') {
                    ReconciledTransaction::create([
                        'space_id' => $space->id,
                        'account_id' => $account->id,
                        'fitid' => $fitid,
                        'amount_cents' => $amountCents,
                        'type' => 'debit',
                        'posted_at' => $postedAt,
                        'memo' => $memo,
                        'matched_type' => 'ignored',
                    ]);
                    $ignoredCount++;

                    continue;
                }

                if ($action === 'match_payable' && ! empty($txData['payable_id'])) {
                    $payableId = (int) $txData['payable_id'];
                    Payable::query()->where('space_id', $space->id)->findOrFail($payableId);

                    $idemKey = $idempotencyPrefix.'-pay-'.$fitid.'-'.Str::random(6);
                    $this->payPayable->handle(
                        $user,
                        $space,
                        $payableId,
                        $account->id,
                        $amountCents,
                        $postedAt,
                        $idemKey
                    );

                    $movement = AccountMovement::query()
                        ->where('account_id', $account->id)
                        ->where('effective_date', $postedAt)
                        ->latest('id')
                        ->first();

                    ReconciledTransaction::create([
                        'space_id' => $space->id,
                        'account_id' => $account->id,
                        'fitid' => $fitid,
                        'amount_cents' => $amountCents,
                        'type' => 'debit',
                        'posted_at' => $postedAt,
                        'memo' => $memo,
                        'matched_type' => 'payable',
                        'matched_id' => $payableId,
                        'account_movement_id' => $movement?->id,
                    ]);
                    $reconciledCount++;
                } elseif ($action === 'match_installment' && ! empty($txData['installment_id'])) {
                    $installmentId = (int) $txData['installment_id'];
                    Installment::query()->where('space_id', $space->id)->findOrFail($installmentId);

                    $idemKey = $idempotencyPrefix.'-rec-'.$fitid.'-'.Str::random(6);
                    $this->receiveInstallment->handle(
                        $user,
                        $space,
                        $installmentId,
                        $account->id,
                        $amountCents,
                        $postedAt,
                        $idemKey
                    );

                    $movement = AccountMovement::query()
                        ->where('account_id', $account->id)
                        ->where('effective_date', $postedAt)
                        ->latest('id')
                        ->first();

                    ReconciledTransaction::create([
                        'space_id' => $space->id,
                        'account_id' => $account->id,
                        'fitid' => $fitid,
                        'amount_cents' => $amountCents,
                        'type' => 'credit',
                        'posted_at' => $postedAt,
                        'memo' => $memo,
                        'matched_type' => 'installment',
                        'matched_id' => $installmentId,
                        'account_movement_id' => $movement?->id,
                    ]);
                    $reconciledCount++;
                } elseif ($action === 'new_movement') {
                    $categoryId = ! empty($txData['category_id']) ? (int) $txData['category_id'] : null;
                    if ($categoryId !== null) {
                        Category::query()->where('space_id', $space->id)->findOrFail($categoryId);
                    }

                    $isDebit = (isset($txData['type']) && $txData['type'] === 'debit') || (isset($txData['amount_cents']) && $txData['amount_cents'] > 0 && ! empty($txData['is_debit']));
                    $description = $memo !== '' ? $memo : 'Movimentação bancária avulsa';

                    if ($isDebit) {
                        $payable = Payable::create([
                            'space_id' => $space->id,
                            'kind' => 'single',
                            'description' => $description,
                            'payee' => 'Extrato Bancário',
                            'category_id' => $categoryId,
                            'amount_cents' => $amountCents,
                            'due_date' => $postedAt,
                        ]);

                        $idemKey = $idempotencyPrefix.'-new-pay-'.$fitid.'-'.Str::random(6);
                        $this->payPayable->handle(
                            $user,
                            $space,
                            $payable->id,
                            $account->id,
                            $amountCents,
                            $postedAt,
                            $idemKey
                        );

                        $movement = AccountMovement::query()
                            ->where('account_id', $account->id)
                            ->where('effective_date', $postedAt)
                            ->latest('id')
                            ->first();

                        ReconciledTransaction::create([
                            'space_id' => $space->id,
                            'account_id' => $account->id,
                            'fitid' => $fitid,
                            'amount_cents' => $amountCents,
                            'type' => 'debit',
                            'posted_at' => $postedAt,
                            'memo' => $memo,
                            'matched_type' => 'new_movement_payable',
                            'matched_id' => $payable->id,
                            'account_movement_id' => $movement?->id,
                        ]);
                        $reconciledCount++;
                    } else {
                        $agreement = $space->agreements()->create([
                            'description' => $description,
                            'payer' => 'Extrato Bancário',
                            'category_id' => $categoryId,
                            'total_cents' => $amountCents,
                            'installment_count' => 1,
                            'first_due_date' => $postedAt,
                        ]);

                        $installment = $agreement->installments()->create([
                            'space_id' => $space->id,
                            'number' => 1,
                            'amount_cents' => $amountCents,
                            'due_date' => $postedAt,
                        ]);

                        $idemKey = $idempotencyPrefix.'-new-rec-'.$fitid.'-'.Str::random(6);
                        $this->receiveInstallment->handle(
                            $user,
                            $space,
                            $installment->id,
                            $account->id,
                            $amountCents,
                            $postedAt,
                            $idemKey
                        );

                        $movement = AccountMovement::query()
                            ->where('account_id', $account->id)
                            ->where('effective_date', $postedAt)
                            ->latest('id')
                            ->first();

                        ReconciledTransaction::create([
                            'space_id' => $space->id,
                            'account_id' => $account->id,
                            'fitid' => $fitid,
                            'amount_cents' => $amountCents,
                            'type' => 'credit',
                            'posted_at' => $postedAt,
                            'memo' => $memo,
                            'matched_type' => 'new_movement_agreement',
                            'matched_id' => $agreement->id,
                            'account_movement_id' => $movement?->id,
                        ]);
                        $reconciledCount++;
                    }
                }
            }
        });

        return [
            'reconciled_count' => $reconciledCount,
            'ignored_count' => $ignoredCount,
        ];
    }
}
