<?php

namespace App\Http\Controllers\Api;

use App\Actions\Payables\PayPayable;
use App\Actions\Receivables\ReceiveInstallment;
use App\Http\Controllers\Controller;
use App\Models\Account;
use App\Models\Agreement;
use App\Models\ExternalTransactionIdentity;
use App\Models\Payable;
use App\Models\PluggyImportedTransaction;
use App\Models\ReconciledTransaction;
use App\Models\Space;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

class PluggyInboxController extends Controller
{
    public function index(Request $request, Space $space): JsonResponse
    {
        $user = $request->user();
        if (! in_array($space->roleFor($user), ['administrador', 'financeiro', 'visualizador'], true)) {
            return response()->json(['message' => 'Espaço não encontrado.'], 404);
        }

        $query = PluggyImportedTransaction::where('space_id', $space->id)
            ->orderByDesc('posted_at')
            ->orderByDesc('id');

        if ($request->filled('status')) {
            $query->where('inbox_status', (string) $request->input('status'));
        }
        if ($request->filled('account_id')) {
            $query->where('account_id', (int) $request->input('account_id'));
        }
        if ($request->filled('card_id')) {
            $query->where('card_id', (int) $request->input('card_id'));
        }

        $items = $query->paginate(50);

        $summary = [
            'pending_count' => PluggyImportedTransaction::where('space_id', $space->id)->where('inbox_status', 'pending')->count(),
            'review_count' => PluggyImportedTransaction::where('space_id', $space->id)->where('inbox_status', 'review')->count(),
            'reconciled_count' => PluggyImportedTransaction::where('space_id', $space->id)->where('inbox_status', 'reconciled')->count(),
        ];

        return response()->json([
            'summary' => $summary,
            'data' => $items->items(),
            'meta' => [
                'current_page' => $items->currentPage(),
                'last_page' => $items->lastPage(),
                'total' => $items->total(),
            ],
        ]);
    }

    public function reconcile(Request $request, Space $space, PluggyImportedTransaction $transaction): JsonResponse
    {
        $user = $request->user();
        if ($transaction->space_id !== $space->id || ! in_array($space->roleFor($user), ['administrador', 'financeiro'], true)) {
            return response()->json(['message' => 'Movimentação não encontrada.'], 404);
        }

        if (! $transaction->isEligibleForSettlement()) {
            return response()->json([
                'message' => 'Transação inelegível para liquidação (status PENDING, em revisão ou já conciliada).',
            ], 422);
        }

        $space->ensureDateNotClosed($transaction->posted_at->toDateString());

        $validated = $request->validate([
            'action' => ['required', 'string', 'in:link_movement,create_movement'],
            'account_movement_id' => ['nullable', 'integer'],
        ]);

        $reconciled = DB::transaction(function () use ($transaction, $space, $validated): ReconciledTransaction {
            $locked = PluggyImportedTransaction::where('id', $transaction->id)->lockForUpdate()->firstOrFail();
            if ($locked->inbox_status !== 'pending') {
                abort(409, 'Movimentação já processada.');
            }

            $movementId = $validated['account_movement_id'] ?? null;
            if ($validated['action'] === 'create_movement' && $locked->account_id !== null) {
                $account = Account::where('id', $locked->account_id)->where('space_id', $space->id)->lockForUpdate()->firstOrFail();
                $effectiveDate = $locked->posted_at->toDateString();
                $amountStr = number_format($locked->amount_cents / 100, 2, '.', '');

                if ($locked->type === 'credit') {
                    $agreement = Agreement::create([
                        'space_id' => $space->id,
                        'description' => $locked->description,
                        'total_cents' => $locked->amount_cents,
                        'installments_count' => 1,
                        'first_due_date' => $effectiveDate,
                    ]);
                    $installment = $agreement->installments()->create([
                        'number' => 1,
                        'due_date' => $effectiveDate,
                        'amount_cents' => $locked->amount_cents,
                        'status' => 'pending',
                    ]);
                    $receipt = app(ReceiveInstallment::class)->handle($installment, [
                        'account_id' => $account->id,
                        'received_at' => $effectiveDate,
                        'amount' => $amountStr,
                    ]);
                    $movementId = $receipt->movement?->id;
                } else {
                    $payable = Payable::create([
                        'space_id' => $space->id,
                        'description' => $locked->description,
                        'amount_cents' => $locked->amount_cents,
                        'due_date' => $effectiveDate,
                        'status' => 'pending',
                        'is_direct_expense' => true,
                    ]);
                    $payment = app(PayPayable::class)->handle($payable, [
                        'account_id' => $account->id,
                        'paid_at' => $effectiveDate,
                        'amount' => $amountStr,
                    ]);
                    $movementId = $payment->movement?->id;
                }
            }

            $rec = ReconciledTransaction::create([
                'space_id' => $space->id,
                'account_id' => $locked->account_id,
                'fitid' => null,
                'source' => 'pluggy',
                'type' => $locked->type,
                'matched_type' => $movementId !== null ? 'movement' : 'manual',
                'external_identity_id' => $locked->external_identity_id,
                'account_movement_id' => $movementId,
                'amount_cents' => $locked->amount_cents,
                'posted_at' => $locked->posted_at->toDateString(),
                'description' => $locked->description,
            ]);

            $locked->update([
                'inbox_status' => 'reconciled',
                'reconciled_transaction_id' => $rec->id,
            ]);

            if ($locked->external_identity_id !== null) {
                ExternalTransactionIdentity::where('id', $locked->external_identity_id)->update([
                    'status' => 'reconciled',
                    'reconciled_transaction_id' => $rec->id,
                ]);
            }

            return $rec;
        });

        return response()->json(['reconciled_transaction' => $reconciled]);
    }

    public function ignore(Request $request, Space $space, PluggyImportedTransaction $transaction): JsonResponse
    {
        $user = $request->user();
        if ($transaction->space_id !== $space->id || ! in_array($space->roleFor($user), ['administrador', 'financeiro'], true)) {
            return response()->json(['message' => 'Movimentação não encontrada.'], 404);
        }

        $transaction->update(['inbox_status' => 'ignored']);
        if ($transaction->external_identity_id !== null) {
            ExternalTransactionIdentity::where('id', $transaction->external_identity_id)->update(['status' => 'ignored']);
        }

        return response()->json(['ignored' => true]);
    }
}
