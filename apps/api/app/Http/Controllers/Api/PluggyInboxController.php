<?php

namespace App\Http\Controllers\Api;

use App\Actions\Payables\PayPayable;
use App\Actions\Payables\RegisterDirectExpense;
use App\Actions\Receivables\KeyedResult;
use App\Actions\Receivables\ReceiveInstallment;
use App\Actions\Receivables\RegisterDirectIncome;
use App\Domain\Receivables\Money;
use App\Http\Controllers\Controller;
use App\Models\AccountMovement;
use App\Models\ExternalTransactionIdentity;
use App\Models\Installment;
use App\Models\Payable;
use App\Models\Payment;
use App\Models\PluggyImportedTransaction;
use App\Models\ReconciledTransaction;
use App\Models\Space;
use App\Models\User;
use App\Services\Pluggy\PluggyInboxAssistant;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

class PluggyInboxController extends Controller
{
    public function index(Request $request, Space $space, PluggyInboxAssistant $assistant): JsonResponse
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
        if ($request->boolean('to_check')) {
            $query->toCheck();
        }
        if ($request->filled('account_id')) {
            $query->where('account_id', (int) $request->input('account_id'));
        }
        if ($request->filled('card_id')) {
            $query->where('card_id', (int) $request->input('card_id'));
        }

        if ($request->boolean('cards')) {
            $query->whereNotNull('card_id')->where('inbox_status', 'pending');
        }

        // A tela pede mais itens em vez de outra página: o que já foi conferido sai da fila.
        $items = $query->paginate(min(500, max(1, $request->integer('per_page', 50))));

        $summary = [
            'to_check_count' => PluggyImportedTransaction::where('space_id', $space->id)->toCheck()->count(),
            'card_count' => PluggyImportedTransaction::where('space_id', $space->id)->whereNotNull('card_id')->where('inbox_status', 'pending')->count(),
            'pending_count' => PluggyImportedTransaction::where('space_id', $space->id)->where('inbox_status', 'pending')->count(),
            'review_count' => PluggyImportedTransaction::where('space_id', $space->id)->where('inbox_status', 'review')->count(),
            'reconciled_count' => PluggyImportedTransaction::where('space_id', $space->id)->where('inbox_status', 'reconciled')->count(),
        ];

        return response()->json([
            'summary' => $summary,
            'balances' => $assistant->balances($space),
            'data' => $assistant->present($space, collect($items->items())),
            'meta' => [
                'current_page' => $items->currentPage(),
                'last_page' => $items->lastPage(),
                'total' => $items->total(),
            ],
        ]);
    }

    /** Contas em aberto que este movimento pode pagar ou receber, das mais próximas em diante. */
    public function options(Request $request, Space $space, PluggyImportedTransaction $transaction): JsonResponse
    {
        if ($transaction->space_id !== $space->id || ! in_array($space->roleFor($request->user()), ['administrador', 'financeiro'], true)) {
            return response()->json(['message' => 'Movimentação não encontrada.'], 404);
        }

        $isCredit = $transaction->type === 'credit';
        $query = $isCredit
            ? Installment::query()->whereRaw('amount_cents - received_cents >= ?', [$transaction->amount_cents])
                ->whereHas('agreement', fn ($agreement) => $agreement->whereNull('cancelled_at'))->with('agreement:id,description')
            : Payable::query()->whereNull('cancelled_at')->whereRaw('amount_cents - paid_cents >= ?', [$transaction->amount_cents]);
        $items = $query->where('space_id', $space->id)
            ->orderByRaw('ABS(due_date - ?::date)', [$transaction->posted_at->toDateString()])
            ->orderBy('id')
            ->limit(50)
            ->get()
            ->map(fn (Installment|Payable $item): array => [
                'type' => $isCredit ? 'installment' : 'payable',
                'id' => $item->id,
                'title' => $item instanceof Installment ? "{$item->agreement->description} (Parc. {$item->number})" : $item->description,
                'amount' => Money::fromCents($item->remainingCents() ?? 0),
                'due_date' => $item->due_date->toDateString(),
            ]);

        return response()->json(['data' => $items]);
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

        if ($transaction->account_id === null) {
            return response()->json([
                'message' => 'A conciliação de movimentações de cartão ainda não está disponível.',
            ], 422);
        }

        $space->ensureDateNotClosed($transaction->posted_at->toDateString());

        $validated = $request->validate([
            'action' => ['required', 'string', 'in:link_movement,create_movement,settle_payable,settle_installment'],
            'account_movement_id' => ['nullable', 'integer'],
            'payable_id' => ['required_if:action,settle_payable', 'integer'],
            'installment_id' => ['required_if:action,settle_installment', 'integer'],
            'counterparty_name' => ['nullable', 'string', 'max:120'],
            'category_id' => ['nullable', 'integer'],
        ]);
        $this->validateTarget($space, $transaction, $validated);

        $reconciled = DB::transaction(function () use ($user, $transaction, $space, $validated): ReconciledTransaction {
            $locked = PluggyImportedTransaction::where('id', $transaction->id)->lockForUpdate()->firstOrFail();
            if ($locked->inbox_status !== 'pending') {
                abort(409, 'Movimentação já processada.');
            }

            $movement = match ($validated['action']) {
                'create_movement' => $this->createMovement($user, $space, $locked, $validated),
                'settle_payable' => $this->settlePayable($user, $space, $locked, (int) $validated['payable_id']),
                'settle_installment' => $this->settleInstallment($user, $space, $locked, (int) $validated['installment_id']),
                default => $this->findMovement($locked, $validated['account_movement_id'] ?? null),
            };
            [$matchedType, $matchedId] = match ($validated['action']) {
                'settle_payable' => ['payable', (int) $validated['payable_id']],
                'settle_installment' => ['installment', (int) $validated['installment_id']],
                default => [$movement !== null ? 'movement' : 'manual', null],
            };

            $rec = ReconciledTransaction::create([
                'space_id' => $space->id,
                'account_id' => $locked->account_id,
                'fitid' => null,
                'source' => 'pluggy',
                'type' => $locked->type,
                'matched_type' => $matchedType,
                'matched_id' => $matchedId,
                'external_identity_id' => $locked->external_identity_id,
                'account_movement_id' => $movement?->id,
                'amount_cents' => $locked->amount_cents,
                'posted_at' => $locked->posted_at->toDateString(),
                'memo' => mb_substr((string) $locked->description, 0, 255),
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

    /**
     * Conta e categoria precisam ser deste espaço e do lado certo do dinheiro.
     *
     * @param  array<string, mixed>  $data
     */
    private function validateTarget(Space $space, PluggyImportedTransaction $transaction, array $data): void
    {
        $isCredit = $transaction->type === 'credit';
        $errors = [];

        if ($data['action'] === 'settle_payable' && ($isCredit || ! Payable::where('space_id', $space->id)->whereKey($data['payable_id'])->exists())) {
            $errors['payable_id'] = 'Conta a pagar não encontrada para esta saída.';
        }
        if ($data['action'] === 'settle_installment' && (! $isCredit || ! Installment::where('space_id', $space->id)->whereKey($data['installment_id'])->exists())) {
            $errors['installment_id'] = 'Conta a receber não encontrada para esta entrada.';
        }
        if (isset($data['category_id']) && ! $space->categories()->where('type', $isCredit ? 'income' : 'expense')->whereKey($data['category_id'])->exists()) {
            $errors['category_id'] = 'Categoria não encontrada para este tipo de movimento.';
        }

        if ($errors !== []) {
            throw ValidationException::withMessages($errors);
        }
    }

    private function settlePayable(User $user, Space $space, PluggyImportedTransaction $transaction, int $payableId): AccountMovement
    {
        $result = $this->accepted(app(PayPayable::class)->handle(
            $user, $space, $payableId, $transaction->account_id, $transaction->amount_cents,
            $transaction->posted_at->toDateString(), "pluggy-inbox-{$transaction->id}",
        ));

        return AccountMovement::where('payment_id', $result->ref('payment_id'))->sole();
    }

    private function settleInstallment(User $user, Space $space, PluggyImportedTransaction $transaction, int $installmentId): AccountMovement
    {
        $result = $this->accepted(app(ReceiveInstallment::class)->handle(
            $user, $space, $installmentId, $transaction->account_id, $transaction->amount_cents,
            $transaction->posted_at->toDateString(), "pluggy-inbox-{$transaction->id}",
        ));

        return AccountMovement::where('receipt_id', $result->receiptId)->sole();
    }

    /** Desfaz também a recusa gravada na chave: a pessoa pode corrigir e tentar de novo. */
    private function accepted(KeyedResult $result): KeyedResult
    {
        if ($result->rejected()) {
            throw ValidationException::withMessages($result->errors);
        }

        return $result;
    }

    /** @param  array<string, mixed>  $choice */
    private function createMovement(User $user, Space $space, PluggyImportedTransaction $transaction, array $choice): AccountMovement
    {
        $counterparty = trim((string) ($choice['counterparty_name'] ?? '')) ?: $transaction->counterpartyName();
        $description = trim((string) $transaction->description);
        $isCredit = $transaction->type === 'credit';
        $data = [
            'account_id' => $transaction->account_id,
            'amount' => number_format($transaction->amount_cents / 100, 2, '.', ''),
            // Receita não tem campo de pagador: o nome identifica o lançamento.
            'description' => mb_substr(($isCredit ? $counterparty : null) ?? $description, 0, 120) ?: 'Movimentação bancária',
            'category_id' => isset($choice['category_id']) ? (int) $choice['category_id'] : null,
            $isCredit ? 'received_on' : 'paid_on' => $transaction->posted_at->toDateString(),
        ];
        if (! $isCredit) {
            $data['payee'] = $counterparty !== null ? mb_substr($counterparty, 0, 120) : null;
        }
        $key = "pluggy-inbox-{$transaction->id}";

        $result = $this->accepted($isCredit
            ? app(RegisterDirectIncome::class)->handle($user, $space, $data, $key, RegisterDirectIncome::fingerprint($space, $data))
            : app(RegisterDirectExpense::class)->handle($user, $space, $data, $key, RegisterDirectExpense::fingerprint($space, $data)));

        return $isCredit
            ? AccountMovement::where('receipt_id', $result->receiptId)->sole()
            : AccountMovement::whereIn('payment_id', Payment::where('payable_id', $result->ref('payable_id'))->select('id'))->sole();
    }

    private function findMovement(PluggyImportedTransaction $transaction, ?int $movementId): ?AccountMovement
    {
        if ($movementId === null) {
            return null;
        }

        $movement = AccountMovement::where('id', $movementId)
            ->where('account_id', $transaction->account_id)
            ->where('amount_cents', $transaction->type === 'credit' ? $transaction->amount_cents : -$transaction->amount_cents)
            ->lockForUpdate()
            ->first();

        if ($movement === null || ReconciledTransaction::where('account_movement_id', $movement->id)->exists()) {
            throw ValidationException::withMessages([
                'account_movement_id' => 'Lançamento não encontrado nesta conta, com valor diferente ou já conciliado.',
            ]);
        }

        return $movement;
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
