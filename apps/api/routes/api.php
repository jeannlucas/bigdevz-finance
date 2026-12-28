<?php

use App\Http\Controllers\Api\AccessController;
use App\Http\Controllers\Api\AccountController;
use App\Http\Controllers\Api\AccountingPeriodController;
use App\Http\Controllers\Api\AgreementController;
use App\Http\Controllers\Api\AlertController;
use App\Http\Controllers\Api\AuditController;
use App\Http\Controllers\Api\AuthController;
use App\Http\Controllers\Api\CardController;
use App\Http\Controllers\Api\CashFlowController;
use App\Http\Controllers\Api\CategoryController;
use App\Http\Controllers\Api\FinancialInstitutionController;
use App\Http\Controllers\Api\InstallmentController;
use App\Http\Controllers\Api\PasswordRecoveryController;
use App\Http\Controllers\Api\PayableController;
use App\Http\Controllers\Api\PaymentController;
use App\Http\Controllers\Api\PluggyConnectionController;
use App\Http\Controllers\Api\PluggyInboxController;
use App\Http\Controllers\Api\PushController;
use App\Http\Controllers\Api\ReceiptController;
use App\Http\Controllers\Api\ReceiptReversalController;
use App\Http\Controllers\Api\RecurrenceController;
use App\Http\Controllers\Api\SpaceController;
use App\Http\Controllers\Api\SpaceMemberController;
use App\Http\Controllers\Api\StatementController;
use App\Http\Controllers\Api\TransferController;
use App\Http\Controllers\Api\WiseWalletController;
use App\Http\Middleware\GuardAccountAccess;
use Illuminate\Support\Facades\Route;

// IDs são numéricos e cabem em BIGINT; o resto vira 404 antes do banco.
Route::pattern('space', '[1-9][0-9]{0,17}');
Route::pattern('account', '[1-9][0-9]{0,17}');
Route::pattern('agreement', '[1-9][0-9]{0,17}');
Route::pattern('installment', '[1-9][0-9]{0,17}');
Route::pattern('receipt', '[1-9][0-9]{0,17}');
Route::pattern('category', '[1-9][0-9]{0,17}');
Route::pattern('member', '[1-9][0-9]{0,17}');
Route::pattern('user', '[1-9][0-9]{0,17}');
foreach (['payable', 'payment', 'recurrence', 'card', 'transfer', 'loan'] as $parameter) {
    Route::pattern($parameter, '[1-9][0-9]{0,17}');
}

Route::get('/up', fn () => response()->json(['status' => 'ok']));

Route::get('/health', function () {
    $start = microtime(true);
    $dbOk = false;
    $dbLatency = 0;
    try {
        DB::connection()->getPdo()->query('SELECT 1')->fetch();
        $dbOk = true;
        $dbLatency = round((microtime(true) - $start) * 1000, 2);
    } catch (Throwable) {
        $dbOk = false;
    }

    $storageOk = is_writable(storage_path('framework/cache'));

    $status = $dbOk && $storageOk ? 'ok' : 'unhealthy';
    $code = $status === 'ok' ? 200 : 503;

    return response()->json([
        'status' => $status,
        'revision' => getenv('FINANCE_RELEASE_SHA') ?: null,
        'timestamp' => now()->toIso8601String(),
        'services' => [
            'database' => [
                'status' => $dbOk ? 'ok' : 'unhealthy',
                'latency_ms' => $dbLatency,
                'driver' => config('database.default'),
            ],
            'storage' => [
                'status' => $storageOk ? 'ok' : 'unhealthy',
            ],
        ],
    ], $code);
});

Route::post('/auth/forgot-password', [PasswordRecoveryController::class, 'requestLink'])->middleware('throttle:5,1,forgot-password');
Route::post('/auth/reset-password', [PasswordRecoveryController::class, 'reset'])->middleware('throttle:10,1,reset-password');
Route::post('/auth/login', [AuthController::class, 'login'])->middleware('throttle:login');

Route::middleware(['auth:sanctum', GuardAccountAccess::class])->group(function () {
    Route::post('/auth/logout', [AuthController::class, 'logout']);
    Route::get('/me', [AuthController::class, 'me']);
    Route::patch('/me', [AuthController::class, 'updateProfile']);
    Route::post('/me/password', [AuthController::class, 'createPassword'])->middleware('throttle:10,1,create-password');

    // Pessoas com acesso ao Finance: só o dono.
    Route::get('/access/users', [AccessController::class, 'index']);
    Route::post('/access/users', [AccessController::class, 'store'])->middleware('throttle:10,1,access-users');
    Route::post('/access/users/{user}/password', [AccessController::class, 'renewPassword'])->middleware('throttle:10,1,access-password');

    Route::get('/spaces', [SpaceController::class, 'index']);

    // Notificações no aparelho (Web Push).
    Route::get('/push', [PushController::class, 'show']);
    Route::post('/push/subscriptions', [PushController::class, 'subscribe'])->middleware('throttle:20,1,push-subscribe');
    Route::post('/push/unsubscribe', [PushController::class, 'unsubscribe']);
    Route::patch('/push/preferences', [PushController::class, 'preferences']);
    Route::post('/push/test', [PushController::class, 'test'])->middleware('throttle:5,1,push-test');

    // Meu Pluggy BYOC (conexão individual por usuário, desabilitado por padrão via feature flag)
    Route::prefix('/pluggy')->group(function () {
        Route::get('/status', [PluggyConnectionController::class, 'status']);
        Route::post('/connection', [PluggyConnectionController::class, 'storeConnection'])->middleware('throttle:15,1');
        Route::delete('/connection', [PluggyConnectionController::class, 'revokeConnection']);
        Route::post('/items', [PluggyConnectionController::class, 'registerItem'])->middleware('throttle:15,1');
        Route::post('/items/{item}/links', [PluggyConnectionController::class, 'linkAccounts']);
        Route::post('/items/{item}/sync', [PluggyConnectionController::class, 'syncItem'])->middleware('throttle:10,1');
    });

    Route::prefix('/spaces/{space}')->group(function () {
        Route::get('/pluggy/inbox', [PluggyInboxController::class, 'index']);
        Route::get('/pluggy/inbox/{transaction}/options', [PluggyInboxController::class, 'options']);
        Route::post('/pluggy/inbox/{transaction}/reconcile', [PluggyInboxController::class, 'reconcile']);
        Route::post('/pluggy/inbox/{transaction}/ignore', [PluggyInboxController::class, 'ignore']);
        Route::get('/summary', [SpaceController::class, 'summary']);
        Route::get('/statement', [StatementController::class, 'index']);
        Route::get('/cash-flow', [CashFlowController::class, 'index']);
        Route::get('/institutions', [FinancialInstitutionController::class, 'index']);
        Route::post('/institutions', [FinancialInstitutionController::class, 'store']);
        Route::patch('/institutions/{institution}', [FinancialInstitutionController::class, 'update']);
        Route::post('/institutions/{institution}/attach', [FinancialInstitutionController::class, 'attach']);

        Route::get('/accounts', [AccountController::class, 'index']);
        Route::post('/accounts', [AccountController::class, 'store']);
        Route::get('/accounts/{account}', [AccountController::class, 'show']);
        Route::patch('/accounts/{account}', [AccountController::class, 'update']);
        Route::get('/accounts/{account}/wise/conversions', [WiseWalletController::class, 'history']);
        Route::post('/accounts/{account}/wise/conversions', [WiseWalletController::class, 'convert']);
        Route::post('/accounts/{account}/wise/conversions/{conversion}/reversal', [WiseWalletController::class, 'reverse']);
        Route::patch('/accounts/{account}/wise/currencies/{currency}/quote', [WiseWalletController::class, 'quote']);
        Route::get('/accounts/{account}/wise/currencies/{currency}/market-rate', [WiseWalletController::class, 'marketRate']);
        Route::post('/accounts/{account}/wise/currencies', [WiseWalletController::class, 'storeCurrency']);
        Route::post('/accounts/{account}/archive', [AccountController::class, 'archive']);
        Route::post('/accounts/{account}/unarchive', [AccountController::class, 'unarchive']);
        Route::post('/accounts/{account}/opening-adjustment', [AccountController::class, 'adjustOpening']);
        Route::get('/transfers', [TransferController::class, 'index']);
        Route::post('/transfers', [TransferController::class, 'store']);
        Route::get('/transfers/{transfer}', [TransferController::class, 'show']);
        Route::post('/transfers/{transfer}/reversal', [TransferController::class, 'reverse']);
        Route::get('/agreements', [AgreementController::class, 'index']);
        Route::post('/agreements/recurrence-preview', [AgreementController::class, 'recurrencePreview']);
        Route::post('/agreements', [AgreementController::class, 'store']);
        Route::post('/agreements/direct-income', [AgreementController::class, 'directIncome']);
        Route::get('/agreements/{agreement}', [AgreementController::class, 'show']);
        Route::patch('/agreements/{agreement}', [AgreementController::class, 'update']);
        Route::post('/agreements/{agreement}/cancel', [AgreementController::class, 'cancel']);
        Route::get('/installments/{installment}', [InstallmentController::class, 'show']);
        Route::post('/installments/{installment}/receipts', [ReceiptController::class, 'store']);
        Route::post('/receipts/{receipt}/reversal', [ReceiptReversalController::class, 'reverse']);
        Route::post('/receipts/{receipt}/correction', [ReceiptReversalController::class, 'correct']);

        // A pagar.
        Route::get('/payables', [PayableController::class, 'index']);
        Route::post('/payables', [PayableController::class, 'store']);
        Route::post('/payables/direct-expense', [PayableController::class, 'directExpense']);
        Route::post('/payables/preview', [PayableController::class, 'preview']);
        Route::post('/payables/recurrence-preview', [PayableController::class, 'recurrencePreview']);
        Route::get('/payables/{payable}', [PayableController::class, 'show']);
        Route::patch('/payables/{payable}', [PayableController::class, 'update']);
        Route::post('/payables/{payable}/cancel', [PayableController::class, 'cancel']);
        Route::post('/payables/{payable}/payments', [PaymentController::class, 'store']);
        Route::post('/payables/{payable}/payments/{payment}/reversals', [PaymentController::class, 'reverse']);
        Route::post('/payments/{payment}/reversal', [PaymentController::class, 'reverse']);
        Route::post('/payments/{payment}/correction', [PaymentController::class, 'correct']);
        Route::get('/recurrences', [RecurrenceController::class, 'index']);
        Route::patch('/recurrences/{recurrence}', [RecurrenceController::class, 'update']);
        Route::post('/recurrences/{recurrence}/end', [RecurrenceController::class, 'end']);
        Route::get('/cards', [CardController::class, 'index']);
        Route::post('/cards', [CardController::class, 'store']);
        Route::post('/cards/{card}/archive', [CardController::class, 'archive']);
        Route::post('/cards/{card}/unarchive', [CardController::class, 'unarchive']);

        // Categorias.
        Route::get('/categories', [CategoryController::class, 'index']);
        Route::post('/categories', [CategoryController::class, 'store']);
        Route::match(['put', 'patch'], '/categories/{category}', [CategoryController::class, 'update']);
        Route::delete('/categories/{category}', [CategoryController::class, 'destroy']);

        // Período Contábil (Fechamento e Reabertura).
        Route::get('/closing', [AccountingPeriodController::class, 'show']);
        Route::post('/closing', [AccountingPeriodController::class, 'close']);
        Route::post('/reopen', [AccountingPeriodController::class, 'reopen']);

        // Auditoria do Gestor.
        Route::get('/audit', [AuditController::class, 'index']);

        // Gestão de Membros e Papéis do Espaço (RBAC).
        Route::get('/members', [SpaceMemberController::class, 'index']);
        Route::post('/members', [SpaceMemberController::class, 'store']);
        Route::delete('/members/{member}', [SpaceMemberController::class, 'destroy']);

        // Alertas e Notificações (Sininho).
        Route::get('/alerts', [AlertController::class, 'index']);
        Route::get('/alerts/badge', [AlertController::class, 'badge']);
        Route::post('/alerts/read-all', [AlertController::class, 'readAll']);
        Route::post('/alerts/{alertKey}/read', [AlertController::class, 'read']);
        Route::post('/alerts/{alertKey}/dismiss', [AlertController::class, 'dismiss']);
    });
});
