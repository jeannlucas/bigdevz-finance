<?php

namespace App\Http\Controllers\Api;

use App\Actions\Reconciliation\ReconcileImportedTransactions;
use App\Http\Controllers\Controller;
use App\Models\Account;
use App\Services\OfxParserService;
use App\Services\Reconciliation\NormalizedBankTransaction;
use App\Services\Reconciliation\ReconciliationMatcherService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class OfxReconciliationController extends Controller
{
    public function __construct(
        private readonly OfxParserService $parser,
        private readonly ReconciliationMatcherService $matcher,
        private readonly ReconcileImportedTransactions $reconcileAction,
    ) {}

    public function parse(Request $request, string $space): JsonResponse
    {
        $spaceModel = $this->space($request, $space);

        $request->validate([
            'account_id' => ['required', 'integer'],
            'ofx_content' => ['required_without:ofx_file', 'string', 'max:10485760'],
            'ofx_file' => ['required_without:ofx_content', 'file', 'max:10240'],
        ]);

        $account = Account::query()->where('space_id', $spaceModel->id)->findOrFail($request->integer('account_id'));

        $content = $request->hasFile('ofx_file')
            ? file_get_contents($request->file('ofx_file')->getRealPath())
            : (string) $request->input('ofx_content');

        try {
            $parsed = $this->parser->parse($content);
        } catch (\Throwable) {
            return response()->json([
                'message' => 'Nenhuma transação válida encontrada no arquivo OFX.',
                'errors' => ['ofx_file' => ['Arquivo OFX inválido, vazio ou malformado.']],
            ], 422);
        }

        if (empty($parsed)) {
            return response()->json([
                'message' => 'Nenhuma transação válida encontrada no arquivo OFX.',
                'errors' => ['ofx_file' => ['O arquivo OFX não contém transações bancárias (<STMTTRN>).']],
            ], 422);
        }

        $normalized = array_map(
            fn (array $tx) => new NormalizedBankTransaction(
                externalId: $tx['fitid'],
                type: $tx['type'],
                amountCents: $tx['amount_cents'],
                postedAt: $tx['posted_at'],
                memo: $tx['memo'],
            ),
            $parsed
        );

        $result = $this->matcher->suggestMatches($spaceModel, $account, $normalized);

        return response()->json([
            'data' => [
                'account' => [
                    'id' => $account->id,
                    'name' => $account->name,
                ],
                'transactions_count' => count($result['transactions']),
                'already_reconciled_count' => $result['already_reconciled_count'],
                'transactions' => $result['transactions'],
            ],
        ]);
    }

    public function reconcile(Request $request, string $space): JsonResponse
    {
        $spaceModel = $this->space($request, $space);
        $user = $request->user();

        // RBAC: Usuários com perfil somente leitura/consulta (ex.: contador) são bloqueados de realizar conciliação
        $spaceModel->ensureCan($user, 'pay_payable');

        $request->validate([
            'account_id' => ['required', 'integer'],
            'transactions' => ['required', 'array', 'min:1'],
            'transactions.*.fitid' => ['required', 'string'],
            'transactions.*.action' => ['required', 'in:match_payable,match_installment,new_movement,ignore'],
            'transactions.*.amount_cents' => ['required', 'integer', 'min:1'],
            'transactions.*.posted_at' => ['required', 'date_format:Y-m-d'],
            'transactions.*.memo' => ['nullable', 'string'],
            'transactions.*.payable_id' => ['nullable', 'integer'],
            'transactions.*.installment_id' => ['nullable', 'integer'],
            'transactions.*.category_id' => ['nullable', 'integer'],
        ]);

        $account = Account::query()->where('space_id', $spaceModel->id)->findOrFail($request->integer('account_id'));

        $result = $this->reconcileAction->handle(
            $user,
            $spaceModel,
            $account,
            $request->input('transactions'),
            'ofx'
        );

        return response()->json([
            'message' => 'Conciliação processada com sucesso.',
            'data' => $result,
        ]);
    }
}
