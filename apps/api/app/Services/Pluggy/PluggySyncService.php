<?php

namespace App\Services\Pluggy;

use App\Actions\Accounts\AdjustAccountOpening;
use App\Models\AccountMovement;
use App\Models\ExternalTransactionIdentity;
use App\Models\PluggyAccountLink;
use App\Models\PluggyImportedTransaction;
use App\Models\PluggyItem;
use App\Models\PluggySyncLog;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Throwable;

class PluggySyncService
{
    public function __construct(
        private readonly PluggyEncryptionService $encryption,
        private readonly PluggyApiClient $client,
        private readonly PluggyTransactionNormalizer $normalizer,
        private readonly PluggyMoneyParser $moneyParser,
        private readonly AdjustAccountOpening $adjustOpening,
    ) {}

    public function syncItem(PluggyItem $item, string $trigger = 'manual'): PluggySyncLog
    {
        $log = PluggySyncLog::create([
            'pluggy_connection_id' => $item->pluggy_connection_id,
            'user_id' => $item->user_id,
            'pluggy_item_id' => $item->id,
            'trigger' => $trigger,
            'status' => 'running',
            'started_at' => now(),
        ]);

        $lock = Cache::lock("pluggy:sync:item:{$item->id}", 300);
        if (! $lock->get()) {
            $log->update([
                'status' => 'failed',
                'error_code' => 'SYNC_LOCKED',
                'error_message' => 'Sincronização já está em andamento para este item.',
                'finished_at' => now(),
            ]);

            return $log;
        }

        try {
            $item->refresh();
            $connection = $item->connection;

            if ($connection === null || ! $connection->isUsable() || $item->isRevoked()) {
                $log->update([
                    'status' => 'revoked',
                    'error_code' => 'CONNECTION_REVOKED',
                    'error_message' => 'Conexão ou item revogado antes do início da sincronização.',
                    'finished_at' => now(),
                ]);

                return $log;
            }

            $clientId = $this->encryption->decrypt($connection->client_id_encrypted, $connection->encryption_key_version);
            $clientSecret = $this->encryption->decrypt($connection->client_secret_encrypted, $connection->encryption_key_version);
            $apiKey = $this->client->authenticate($clientId, $clientSecret, $connection->id);

            $remoteItem = $this->client->getItem($apiKey, $item->pluggy_item_id);
            $item->update([
                'connector_id' => $remoteItem['connector']['id'] ?? $item->connector_id,
                'institution_name' => $remoteItem['connector']['name'] ?? $item->institution_name,
                'status' => (string) ($remoteItem['status'] ?? $item->status),
                'execution_status' => isset($remoteItem['executionStatus']) ? (string) $remoteItem['executionStatus'] : null,
                'consent_expires_at' => isset($remoteItem['consentExpiresAt']) ? CarbonImmutable::parse((string) $remoteItem['consentExpiresAt']) : $item->consent_expires_at,
            ]);

            $remoteAccounts = $this->client->listAccounts($apiKey, $item->pluggy_item_id);
            $accountsById = [];
            foreach ($remoteAccounts as $acc) {
                if (isset($acc['id'])) {
                    $accountsById[(string) $acc['id']] = $acc;
                }
            }

            $links = $item->accountLinks()->where('is_active', true)->get();

            if ($links->isEmpty()) {
                throw new \RuntimeException('Nenhuma conta ou cartão vinculado para sincronizar.');
            }
            $accountsUpdated = 0;
            $transactionsImported = 0;
            $pendingCount = 0;
            $reviewCount = 0;
            $diagnostics = [];

            foreach ($links as $link) {
                if ($this->wasRevoked($item->id, $connection->id)) {
                    $log->update([
                        'status' => 'revoked',
                        'accounts_updated' => $accountsUpdated,
                        'transactions_imported' => $transactionsImported,
                        'pending_count' => $pendingCount,
                        'review_count' => $reviewCount,
                        'error_code' => 'REVOKED_DURING_SYNC',
                        'error_message' => 'Sincronização interrompida por revogação da conexão.',
                        'finished_at' => now(),
                    ]);

                    return $log;
                }

                if (isset($accountsById[$link->pluggy_account_id])) {
                    $this->updateReferenceBalance($link, $accountsById[$link->pluggy_account_id]);
                    $accountsUpdated++;
                }

                $stats = $this->syncAccountTransactions($apiKey, $link, $item->id, $connection->id);
                $transactionsImported += $stats['imported'];
                $pendingCount += $stats['pending'];
                $reviewCount += $stats['review'];
                if ($stats['unsupported_currency'] > 0) {
                    $diagnostics[] = [
                        'code' => 'TRANSACTION_UNSUPPORTED_CURRENCY',
                        'account_link_id' => $link->id,
                        'count' => $stats['unsupported_currency'],
                    ];
                }
                if ($stats['revoked']) {
                    $log->update([
                        'status' => 'revoked',
                        'accounts_updated' => $accountsUpdated,
                        'transactions_imported' => $transactionsImported,
                        'pending_count' => $pendingCount,
                        'review_count' => $reviewCount,
                        'error_code' => 'REVOKED_DURING_SYNC',
                        'error_message' => 'Sincronização interrompida por revogação durante paginação.',
                        'diagnostics_json' => $diagnostics,
                        'finished_at' => now(),
                    ]);

                    return $log;
                }
            }

            $item->update([
                'last_synced_at' => now(),
                'next_auto_sync_at' => now()->addHours((int) config('pluggy.sync_interval_hours', 6)),
            ]);

            $log->update([
                'status' => 'success',
                'accounts_updated' => $accountsUpdated,
                'transactions_imported' => $transactionsImported,
                'pending_count' => $pendingCount,
                'review_count' => $reviewCount,
                'diagnostics_json' => $diagnostics,
                'finished_at' => now(),
            ]);

            return $log;
        } catch (Throwable $e) {
            $log->update([
                'status' => 'failed',
                'error_code' => 'SYNC_ERROR',
                'error_message' => mb_substr($e->getMessage(), 0, 255),
                'finished_at' => now(),
            ]);

            return $log;
        } finally {
            $lock->release();
        }
    }

    /**
     * @param  array<string, mixed>  $remoteAccount
     */
    private function updateReferenceBalance(PluggyAccountLink $link, array $remoteAccount): void
    {
        if (! isset($remoteAccount['balance']) || ! is_scalar($remoteAccount['balance'])) {
            return;
        }

        try {
            $parsed = $this->moneyParser->parseExact((string) $remoteAccount['balance']);
            $link->update([
                'external_balance_cents' => $parsed['cents'],
                'external_balance_at' => now(),
            ]);
        } catch (Throwable) {
            // Saldo de referência inválido não bloqueia importação
        }
    }

    /**
     * @return array{imported: int, pending: int, review: int, unsupported_currency: int, revoked: bool}
     */
    private function syncAccountTransactions(string $apiKey, PluggyAccountLink $link, int $itemId, int $connectionId): array
    {
        $fromDate = $this->resolveFromDate($link);
        $cursor = $link->last_cursor;
        $seenCursors = [];
        $maxPages = max(1, (int) config('pluggy.max_pages_per_sync', 50));

        $imported = 0;
        $pending = 0;
        $review = 0;
        $unsupportedCurrency = 0;

        for ($page = 0; $page < $maxPages; $page++) {
            if ($this->wasRevoked($itemId, $connectionId)) {
                return [
                    'imported' => $imported,
                    'pending' => $pending,
                    'review' => $review,
                    'unsupported_currency' => $unsupportedCurrency,
                    'revoked' => true,
                ];
            }

            $response = $this->client->listTransactionsPage($apiKey, $link->pluggy_account_id, $fromDate, $cursor);
            $results = $response['results'];

            DB::transaction(function () use ($results, $link, &$imported, &$pending, &$review, &$unsupportedCurrency): void {
                foreach ($results as $rawTx) {
                    $norm = $this->normalizer->normalize($rawTx);
                    if (! $norm['valid']) {
                        continue;
                    }
                    if ($link->import_from_date !== null && $norm['posted_at'] < $link->import_from_date->toDateString()) {
                        continue;
                    }

                    $fingerprint = hash('sha256', implode('|', [
                        $norm['posted_at'],
                        $norm['amount_cents'],
                        $norm['type'],
                        mb_strtolower(trim($norm['description'])),
                    ]));

                    $identity = ExternalTransactionIdentity::firstOrCreate(
                        [
                            'space_id' => $link->space_id,
                            'provider' => 'pluggy',
                            'external_tx_id' => $norm['pluggy_transaction_id'],
                        ],
                        [
                            'account_id' => $link->account_id,
                            'card_id' => $link->card_id,
                            'fingerprint_hash' => $fingerprint,
                            'status' => $norm['inbox_status'],
                        ]
                    );

                    $existing = PluggyImportedTransaction::where('space_id', $link->space_id)
                        ->where('pluggy_transaction_id', $norm['pluggy_transaction_id'])
                        ->first();

                    if ($existing !== null) {
                        if ($existing->pluggy_status === 'PENDING' && $norm['pluggy_status'] === 'POSTED' && $existing->inbox_status === 'pending') {
                            $existing->update([
                                'pluggy_status' => 'POSTED',
                                'posted_at' => $norm['posted_at'],
                                'amount_cents' => $norm['amount_cents'],
                                'raw_amount_text' => $norm['raw_amount_text'],
                            ]);
                        }

                        continue;
                    }

                    $possibleDupMovementId = null;
                    if ($link->account_id !== null) {
                        $possibleDupMovementId = AccountMovement::where('account_id', $link->account_id)
                            ->where('amount_cents', $norm['type'] === 'credit' ? $norm['amount_cents'] : -$norm['amount_cents'])
                            ->whereDate('effective_date', $norm['posted_at'])
                            ->value('id');
                    }

                    PluggyImportedTransaction::create([
                        'space_id' => $link->space_id,
                        'account_id' => $link->account_id,
                        'card_id' => $link->card_id,
                        'pluggy_account_link_id' => $link->id,
                        'external_identity_id' => $identity->id,
                        'pluggy_transaction_id' => $norm['pluggy_transaction_id'],
                        'amount_cents' => $norm['amount_cents'],
                        'raw_amount_text' => $norm['raw_amount_text'],
                        'currency_code' => $norm['currency_code'],
                        'original_amount_cents' => $norm['original_amount_cents'],
                        'original_raw_amount_text' => $norm['original_raw_amount_text'],
                        'original_currency_code' => $norm['original_currency_code'],
                        'brl_conversion_provenance' => $norm['brl_conversion_provenance'],
                        'type' => $norm['type'],
                        'posted_at' => $norm['posted_at'],
                        'description' => $norm['description'],
                        'pluggy_status' => $norm['pluggy_status'],
                        'inbox_status' => $norm['inbox_status'],
                        'review_reason' => $norm['review_reason'],
                        'possible_duplicate_of_movement_id' => $possibleDupMovementId,
                        'metadata_json' => $norm['metadata_json'],
                    ]);

                    $imported++;
                    if ($norm['pluggy_status'] === 'PENDING') {
                        $pending++;
                    }
                    if ($norm['inbox_status'] === 'review') {
                        $review++;
                    }
                    if ($norm['review_reason'] === 'unsupported_currency') {
                        $unsupportedCurrency++;
                    }
                }
            });

            $nextCursor = $response['nextCursor'];
            $link->update([
                'last_cursor' => $nextCursor,
                'last_imported_tx_date' => now()->toDateString(),
            ]);

            if ($nextCursor === null || isset($seenCursors[$nextCursor])) {
                $link->update(['last_cursor' => null]);
                $this->applyOpeningBalance($link);
                break;
            }

            $seenCursors[$nextCursor] = true;
            $cursor = $nextCursor;
        }

        return [
            'imported' => $imported,
            'pending' => $pending,
            'review' => $review,
            'unsupported_currency' => $unsupportedCurrency,
            'revoked' => false,
        ];
    }

    /**
     * Conta nova: abertura = saldo do banco menos o que foi importado. Depois
     * de conferir tudo, o saldo do Finance fica igual ao do banco.
     */
    private function applyOpeningBalance(PluggyAccountLink $link): void
    {
        if (! $link->set_opening_balance || $link->external_balance_cents === null || $link->import_from_date === null) {
            return;
        }

        $account = $link->account;
        if ($account !== null && ! $account->movements()->exists()) {
            $imported = (int) PluggyImportedTransaction::where('pluggy_account_link_id', $link->id)
                ->where('pluggy_status', 'POSTED')
                ->where('currency_code', 'BRL')
                ->sum(DB::raw("CASE WHEN type = 'credit' THEN amount_cents ELSE -amount_cents END"));

            $opening = $link->external_balance_cents - $imported;
            $openedOn = $link->import_from_date->toDateString();

            if ($account->opening_balance_cents !== $opening || $account->opening_balance_date->toDateString() !== $openedOn) {
                $result = $this->adjustOpening->handle(
                    $link->user, $link->space, $account->id, $opening, $openedOn,
                    'Saldo informado pelo banco na conexão com o Meu Pluggy', 'pluggy-opening-'.Str::uuid(),
                );
                // Mantém o pedido pendente: a próxima sincronização tenta de novo.
                if ($result->rejected()) {
                    return;
                }
            }
        }

        $link->update(['set_opening_balance' => false]);
    }

    private function resolveFromDate(PluggyAccountLink $link): ?string
    {
        if ($link->last_imported_tx_date !== null) {
            $overlap = max(0, (int) config('pluggy.incremental_overlap_days', 3));

            $from = $link->last_imported_tx_date->subDays($overlap)->toDateString();

            return max($from, $link->import_from_date?->toDateString() ?? $from);
        }

        return $link->import_from_date?->toDateString();
    }

    private function wasRevoked(int $itemId, int $connectionId): bool
    {
        $item = PluggyItem::query()->select(['id', 'revoked_at'])->find($itemId);
        if ($item === null || $item->revoked_at !== null) {
            return true;
        }

        return DB::table('pluggy_connections')
            ->where('id', $connectionId)
            ->where(function ($q): void {
                $q->where('is_active', false)->orWhereNotNull('revoked_at');
            })
            ->exists();
    }
}
