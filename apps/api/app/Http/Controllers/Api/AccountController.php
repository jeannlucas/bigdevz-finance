<?php

namespace App\Http\Controllers\Api;

use App\Actions\Accounts\AdjustAccountOpening;
use App\Actions\Accounts\ArchiveAccount;
use App\Actions\Payables\GenerateObligations;
use App\Actions\Receivables\IdempotentOperations;
use App\Domain\Receivables\Money;
use App\Http\Controllers\Api\Concerns\HandlesIdempotency;
use App\Http\Controllers\Controller;
use App\Http\Resources\AccountOpeningAdjustmentResource;
use App\Http\Resources\AccountResource;
use App\Models\Account;
use App\Models\AccountOpeningAdjustment;
use App\Models\Space;
use App\Rules\MoneyAmount;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\AnonymousResourceCollection;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Validator;
use Illuminate\Validation\ValidationException;

class AccountController extends Controller
{
    use HandlesIdempotency;

    /** Ativas e arquivadas; o app separa as duas por `archived_at`. */
    public function index(Request $request, string $space): AnonymousResourceCollection
    {
        return AccountResource::collection(
            $this->withTotals($this->space($request, $space)->accounts())->orderBy('name')->orderBy('id')->get(),
        );
    }

    public function store(Request $request, string $space): JsonResponse
    {
        $space = $this->space($request, $space);
        $space->ensureCan($request->user(), 'create_account');

        $data = $request->validate([
            'name' => ['required', 'string', 'max:80'],
            'bank_id' => ['nullable', 'string', 'max:32'],
            'opening_balance' => ['required', new MoneyAmount(positive: false, allowNegative: true)],
            'opening_balance_date' => ['required', 'date_format:Y-m-d'],
        ]);

        $space->ensureDateNotClosed($data['opening_balance_date'], 'criação de conta');

        $account = $space->accounts()->create([
            'name' => $data['name'],
            'bank_id' => $data['bank_id'] ?? null,
            'opening_balance_cents' => Money::toCents($data['opening_balance'], allowNegative: true),
            'opening_balance_date' => $data['opening_balance_date'],
        ]);

        return (new AccountResource($account))->response()->setStatusCode(201);
    }

    public function show(Request $request, string $space, string $account): AccountResource
    {
        return new AccountResource($this->find($this->space($request, $space), $account));
    }

    /**
     * Só identificação (nome). Abertura tem fluxo próprio, auditado; espaço e
     * dono não mudam. A mesma conta é atualizada: id, saldo e histórico ficam.
     */
    public function update(Request $request, string $space, string $account): AccountResource
    {
        $space = $this->space($request, $space);
        $model = $space->accounts()->findOrFail($account);
        $data = $request->validate([
            'name' => ['required', 'string', 'max:80'],
            'bank_id' => ['nullable', 'string', 'max:32'],
            'space_id' => ['prohibited'],
            'opening_balance' => ['prohibited'],
            'opening_balance_date' => ['prohibited'],
        ], [
            'space_id.prohibited' => 'A conta não pode mudar de espaço.',
            'opening_balance.prohibited' => 'Use a correção de abertura para alterar o saldo inicial.',
            'opening_balance_date.prohibited' => 'Use a correção de abertura para alterar a data de abertura.',
        ]);
        $updates = ['name' => $data['name']];
        if (array_key_exists('bank_id', $data)) {
            $updates['bank_id'] = $data['bank_id'];
        }
        DB::transaction(function () use ($space, $model, $updates) {
            $account = $space->accounts()->lockForUpdate()->findOrFail($model->id);
            if (array_key_exists('bank_id', $updates) && $account->bank_id === 'wise'
                && $updates['bank_id'] !== 'wise' && $account->wiseCurrencies()->exists()) {
                throw ValidationException::withMessages(['bank_id' => 'A conta possui uma carteira Wise com moedas cadastradas.']);
            }
            $account->update($updates);
        });

        return new AccountResource($this->find($space, $model->id));
    }

    /** Arquivar não muda dinheiro; serializado com recebimentos pelo lock da conta. */
    public function archive(Request $request, string $space, string $account, ArchiveAccount $archive): AccountResource
    {
        $spaceModel = $this->space($request, $space);
        $spaceModel->ensureCan($request->user(), 'archive_account');

        return $this->setArchived($spaceModel, $account, $archive, archived: true);
    }

    public function unarchive(Request $request, string $space, string $account, ArchiveAccount $archive): AccountResource
    {
        $spaceModel = $this->space($request, $space);
        $spaceModel->ensureCan($request->user(), 'archive_account');

        return $this->setArchived($spaceModel, $account, $archive, archived: false);
    }

    public function adjustOpening(Request $request, string $space, string $account, AdjustAccountOpening $adjust, IdempotentOperations $keys): JsonResponse
    {
        $space = $this->space($request, $space);
        $space->ensureCan($request->user(), 'adjust_opening_balance');

        $model = $space->accounts()->findOrFail($account);
        $space->ensureDateNotClosed($model->opening_balance_date, 'ajuste de saldo inicial');
        if ($request->filled('opening_balance_date')) {
            $space->ensureDateNotClosed($request->input('opening_balance_date'), 'ajuste de saldo inicial');
        }

        $key = $this->idempotencyKey($request);

        $validator = Validator::make($request->all(), [
            'opening_balance' => ['required', new MoneyAmount(positive: false, allowNegative: true)],
            'opening_balance_date' => ['required', 'date_format:Y-m-d'],
            'reason' => ['required', 'string', 'min:3', 'max:500'],
        ], [
            'reason.required' => 'Informe o motivo.',
            'reason.min' => 'Descreva o motivo com pelo menos 3 caracteres.',
        ]);
        if ($validator->fails()) {
            $fingerprint = AdjustAccountOpening::fingerprint($model->id, $request->input('opening_balance'), $request->input('opening_balance_date'), $request->input('reason'));

            return $this->rejection($key, $keys->reject($request->user(), $space, $key, IdempotentOperations::OPENING_ADJUSTMENT, $fingerprint, $validator->errors()->toArray()));
        }
        $data = $validator->validated();

        $result = $adjust->handle($request->user(), $space, $model->id, Money::toCents($data['opening_balance'], allowNegative: true), $data['opening_balance_date'], $data['reason'], $key);
        if ($result->rejected()) {
            return $this->rejection($key, $result);
        }

        return response()->json([
            'data' => [
                'adjustment' => new AccountOpeningAdjustmentResource(AccountOpeningAdjustment::query()->findOrFail($result->adjustmentId)),
                'account' => new AccountResource($this->find($space, $model->id)),
                'replayed' => $result->replayed,
            ],
            'idempotency' => $this->idempotency($key, $result),
        ], $result->replayed ? 200 : 201);
    }

    private function setArchived(Space $space, string $account, ArchiveAccount $archive, bool $archived): AccountResource
    {
        $model = $space->accounts()->findOrFail($account);

        return new AccountResource($this->find($space, $archive->handle($space, $model->id, $archived)->id));
    }

    private function find(Space $space, string|int $account): Account
    {
        return $this->withTotals($space->accounts())->with('openingAdjustments')->findOrFail($account);
    }

    private function withTotals($query)
    {
        $month = Carbon::parse(GenerateObligations::today());

        return $query->with('wiseCurrencies')->withSum('movements', 'amount_cents')
            ->withMin('movements', 'effective_date')->withMax('movements', 'effective_date')
            ->withSum(['movements as month_change_cents' => fn ($movements) => $movements->whereBetween('effective_date', [
                $month->copy()->startOfMonth()->toDateString(), $month->copy()->endOfMonth()->toDateString(),
            ])], 'amount_cents');
    }
}
