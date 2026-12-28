<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Account;
use App\Models\Card;
use App\Models\PluggyAccountLink;
use App\Models\PluggyConnection;
use App\Models\PluggyItem;
use App\Models\PluggySyncLog;
use App\Models\Space;
use App\Services\Pluggy\PluggyApiClient;
use App\Services\Pluggy\PluggyEncryptionService;
use App\Services\Pluggy\PluggyFeatureGuard;
use App\Services\Pluggy\PluggySyncService;
use Carbon\CarbonImmutable;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Throwable;

class PluggyConnectionController extends Controller
{
    public function __construct(
        private readonly PluggyFeatureGuard $guard,
        private readonly PluggyEncryptionService $encryption,
        private readonly PluggyApiClient $client,
        private readonly PluggySyncService $syncService,
    ) {}

    public function status(Request $request): JsonResponse
    {
        $user = $request->user();
        $enabled = $this->guard->isEnabledForUser($user);

        if (! $enabled) {
            return response()->json([
                'enabled' => false,
                'allowed_for_user' => false,
                'connection' => null,
                'items' => [],
                'sync_logs' => [],
            ]);
        }

        $connection = PluggyConnection::where('user_id', $user->id)
            ->whereNull('revoked_at')
            ->first();

        $items = $connection
            ? PluggyItem::with('accountLinks')
                ->where('pluggy_connection_id', $connection->id)
                ->whereNull('revoked_at')
                ->orderByDesc('id')
                ->get()
            : collect();

        $logs = PluggySyncLog::where('user_id', $user->id)
            ->orderByDesc('id')
            ->limit(15)
            ->get();

        return response()->json([
            'enabled' => true,
            'allowed_for_user' => true,
            'connection' => $connection ? [
                'id' => $connection->id,
                'label' => $connection->label,
                'is_active' => $connection->is_active,
                'credentials_version' => $connection->credentials_version,
                'encryption_key_version' => $connection->encryption_key_version,
                'last_validated_at' => $connection->last_validated_at?->toIso8601String(),
                'last_error_code' => $connection->last_error_code,
            ] : null,
            'items' => $items->map(fn (PluggyItem $item): array => [
                'id' => $item->id,
                'pluggy_item_id' => $item->pluggy_item_id,
                'connector_id' => $item->connector_id,
                'institution_name' => $item->institution_name,
                'status' => $item->status,
                'execution_status' => $item->execution_status,
                'consent_expires_at' => $item->consent_expires_at?->toIso8601String(),
                'is_consent_expired' => $item->isConsentExpired(),
                'last_synced_at' => $item->last_synced_at?->toIso8601String(),
                'next_auto_sync_at' => $item->next_auto_sync_at?->toIso8601String(),
                'account_links' => $item->accountLinks->map(fn (PluggyAccountLink $link): array => [
                    'id' => $link->id,
                    'space_id' => $link->space_id,
                    'account_id' => $link->account_id,
                    'card_id' => $link->card_id,
                    'pluggy_account_id' => $link->pluggy_account_id,
                    'pluggy_account_name' => $link->pluggy_account_name,
                    'pluggy_account_type' => $link->pluggy_account_type,
                    'external_balance_cents' => $link->external_balance_cents,
                    'external_balance_at' => $link->external_balance_at?->toIso8601String(),
                    'is_active' => $link->is_active,
                ])->values(),
            ])->values(),
            'sync_logs' => $logs,
        ]);
    }

    public function storeConnection(Request $request): JsonResponse
    {
        $user = $request->user();
        if (! $this->guard->isEnabledForUser($user)) {
            return response()->json(['message' => 'Integração Meu Pluggy não habilitada para este usuário.'], 403);
        }

        $validated = $request->validate([
            'label' => ['nullable', 'string', 'max:80'],
            'client_id' => ['required', 'string', 'min:8', 'max:150'],
            'client_secret' => ['required', 'string', 'min:8', 'max:255'],
        ]);

        try {
            $this->client->authenticate($validated['client_id'], $validated['client_secret']);
        } catch (Throwable $e) {
            return response()->json([
                'message' => 'Credenciais Meu Pluggy inválidas ou recusadas pela API Pluggy.',
                'detail' => $e->getMessage(),
            ], 422);
        }

        $encId = $this->encryption->encrypt($validated['client_id']);
        $encSecret = $this->encryption->encrypt($validated['client_secret']);

        $existing = PluggyConnection::where('user_id', $user->id)->whereNull('revoked_at')->first();
        if ($existing !== null) {
            $this->client->invalidateCachedToken($existing->id);
            $existing->update([
                'label' => $validated['label'] ?? $existing->label,
                'client_id_encrypted' => $encId['ciphertext'],
                'client_secret_encrypted' => $encSecret['ciphertext'],
                'credentials_version' => $existing->credentials_version + 1,
                'encryption_key_version' => $encId['version'],
                'is_active' => true,
                'last_validated_at' => now(),
                'last_error_code' => null,
                'disabled_at' => null,
            ]);
            $connection = $existing;
        } else {
            $connection = PluggyConnection::create([
                'user_id' => $user->id,
                'label' => $validated['label'] ?? 'Meu Pluggy',
                'client_id_encrypted' => $encId['ciphertext'],
                'client_secret_encrypted' => $encSecret['ciphertext'],
                'credentials_version' => 1,
                'encryption_key_version' => $encId['version'],
                'is_active' => true,
                'last_validated_at' => now(),
            ]);
        }

        return response()->json([
            'id' => $connection->id,
            'label' => $connection->label,
            'is_active' => $connection->is_active,
            'credentials_version' => $connection->credentials_version,
            'last_validated_at' => $connection->last_validated_at?->toIso8601String(),
        ], 201);
    }

    public function revokeConnection(Request $request): JsonResponse
    {
        $user = $request->user();
        $connection = PluggyConnection::where('user_id', $user->id)->whereNull('revoked_at')->first();
        if ($connection === null) {
            return response()->json(['message' => 'Conexão não encontrada.'], 404);
        }

        DB::transaction(function () use ($connection): void {
            $this->client->invalidateCachedToken($connection->id);

            PluggyItem::where('pluggy_connection_id', $connection->id)
                ->whereNull('revoked_at')
                ->update(['revoked_at' => now()]);

            $connection->update([
                'is_active' => false,
                'revoked_at' => now(),
                'client_id_encrypted' => null,
                'client_secret_encrypted' => null,
            ]);
        });

        return response()->json(['revoked' => true]);
    }

    public function registerItem(Request $request): JsonResponse
    {
        $user = $request->user();
        if (! $this->guard->isEnabledForUser($user)) {
            return response()->json(['message' => 'Integração Meu Pluggy não habilitada.'], 403);
        }

        $validated = $request->validate([
            'pluggy_item_id' => ['required', 'string', 'max:64'],
        ]);

        $connection = PluggyConnection::where('user_id', $user->id)->whereNull('revoked_at')->first();
        if ($connection === null || ! $connection->isUsable()) {
            return response()->json(['message' => 'Cadastre e valide suas credenciais Meu Pluggy primeiro.'], 422);
        }

        $activeCount = PluggyItem::where('user_id', $user->id)->whereNull('revoked_at')->count();
        $maxItems = (int) config('pluggy.max_items_per_user', 5);
        if ($activeCount >= $maxItems) {
            return response()->json(['message' => "Limite máximo de {$maxItems} itens atingido."], 422);
        }

        $clientId = $this->encryption->decrypt($connection->client_id_encrypted, $connection->encryption_key_version);
        $clientSecret = $this->encryption->decrypt($connection->client_secret_encrypted, $connection->encryption_key_version);
        $apiKey = $this->client->authenticate($clientId, $clientSecret, $connection->id);

        try {
            $remoteItem = $this->client->getItem($apiKey, $validated['pluggy_item_id']);
            $remoteAccounts = $this->client->listAccounts($apiKey, $validated['pluggy_item_id']);
        } catch (Throwable $e) {
            return response()->json([
                'message' => 'Não foi possível validar o Item ID na API Pluggy.',
                'detail' => $e->getMessage(),
            ], 422);
        }

        $item = PluggyItem::updateOrCreate(
            [
                'user_id' => $user->id,
                'pluggy_item_id' => $validated['pluggy_item_id'],
            ],
            [
                'pluggy_connection_id' => $connection->id,
                'connector_id' => $remoteItem['connector']['id'] ?? null,
                'institution_name' => $remoteItem['connector']['name'] ?? 'Instituição Pluggy',
                'status' => (string) ($remoteItem['status'] ?? 'UPDATED'),
                'execution_status' => isset($remoteItem['executionStatus']) ? (string) $remoteItem['executionStatus'] : null,
                'consent_expires_at' => isset($remoteItem['consentExpiresAt']) ? CarbonImmutable::parse((string) $remoteItem['consentExpiresAt']) : null,
                'revoked_at' => null,
            ]
        );

        return response()->json([
            'item' => $item,
            'discovered_accounts' => array_map(static fn (array $acc): array => [
                'pluggy_account_id' => (string) ($acc['id'] ?? ''),
                'name' => (string) ($acc['name'] ?? 'Conta'),
                'type' => (string) ($acc['type'] ?? 'BANK'),
                'subtype' => (string) ($acc['subtype'] ?? ''),
                'currency_code' => (string) ($acc['currencyCode'] ?? 'BRL'),
                'balance' => $acc['balance'] ?? null,
            ], $remoteAccounts),
        ], 201);
    }

    public function linkAccounts(Request $request, PluggyItem $item): JsonResponse
    {
        $user = $request->user();
        if ($item->user_id !== $user->id || $item->isRevoked()) {
            return response()->json(['message' => 'Item não encontrado.'], 404);
        }

        $validated = $request->validate([
            'links' => ['required', 'array', 'min:1'],
            'links.*.pluggy_account_id' => ['required', 'string', 'max:64'],
            'links.*.pluggy_account_name' => ['required', 'string', 'max:120'],
            'links.*.pluggy_account_type' => ['required', 'string', 'in:BANK,CREDIT'],
            'links.*.space_id' => ['required', 'integer'],
            'links.*.account_id' => ['nullable', 'integer'],
            'links.*.card_id' => ['nullable', 'integer'],
            'links.*.import_from_date' => ['nullable', 'date_format:Y-m-d', 'before_or_equal:today'],
            'links.*.set_opening_balance' => ['nullable', 'boolean'],
        ]);

        $createdLinks = [];

        DB::transaction(function () use ($validated, $item, $user, &$createdLinks): void {
            foreach ($validated['links'] as $linkData) {
                $space = Space::find($linkData['space_id']);
                if ($space === null || ! in_array($space->roleFor($user), ['administrador', 'financeiro'], true)) {
                    abort(404, 'Espaço não encontrado ou sem permissão.');
                }

                $accountId = $linkData['account_id'] ?? null;
                $cardId = $linkData['card_id'] ?? null;

                $importFrom = $linkData['import_from_date'] ?? now()->subDays(30)->toDateString();
                $setOpening = false;

                if ($accountId !== null) {
                    $account = Account::where('id', $accountId)->where('space_id', $space->id)->first();
                    if ($account === null) {
                        abort(404, 'Conta interna não pertence ao espaço informado.');
                    }

                    $setOpening = (bool) ($linkData['set_opening_balance'] ?? false);
                    if ($setOpening) {
                        $space->ensureCan($user, 'create_account');
                        $space->ensureDateNotClosed($importFrom, 'definição do saldo inicial');
                        if ($account->movements()->exists()) {
                            abort(422, 'O saldo inicial só pode vir do banco em conta sem lançamentos.');
                        }
                    } else {
                        // Antes da abertura nada pode ser lançado na conta.
                        $importFrom = max($importFrom, $account->opening_balance_date->toDateString());
                    }
                }

                if ($cardId !== null) {
                    $cardExists = Card::where('id', $cardId)->where('space_id', $space->id)->exists();
                    if (! $cardExists) {
                        abort(404, 'Cartão interno não pertence ao espaço informado.');
                    }
                }

                $createdLinks[] = PluggyAccountLink::updateOrCreate(
                    [
                        'pluggy_item_id' => $item->id,
                        'pluggy_account_id' => $linkData['pluggy_account_id'],
                    ],
                    [
                        'user_id' => $user->id,
                        'space_id' => $space->id,
                        'account_id' => $accountId,
                        'card_id' => $cardId,
                        'pluggy_account_name' => $linkData['pluggy_account_name'],
                        'pluggy_account_type' => $linkData['pluggy_account_type'],
                        'import_from_date' => $importFrom,
                        'set_opening_balance' => $setOpening,
                        'is_active' => true,
                    ]
                );
            }
        });

        return response()->json(['links' => $createdLinks], 201);
    }

    public function syncItem(Request $request, PluggyItem $item): JsonResponse
    {
        $user = $request->user();
        if ($item->user_id !== $user->id || $item->isRevoked()) {
            return response()->json(['message' => 'Item não encontrado.'], 404);
        }

        if (! $item->accountLinks()->where('is_active', true)->exists()) {
            return response()->json([
                'message' => 'Nenhuma conta ou cartão vinculado para sincronizar. Conclua a configuração antes de sincronizar.',
            ], 422);
        }

        $cooldown = (int) config('pluggy.manual_sync_cooldown_seconds', 300);
        if ($item->last_synced_at !== null && $item->last_synced_at->diffInSeconds(now()) < $cooldown && ! app()->runningUnitTests()) {
            return response()->json([
                'message' => 'Você acabou de importar. Aguarde alguns minutos para tentar de novo; o Meu Pluggy atualiza os dados a cada 24 horas.',
            ], 429);
        }

        $log = $this->syncService->syncItem($item, 'manual');

        return response()->json([
            'sync_log' => $log,
        ]);
    }
}
