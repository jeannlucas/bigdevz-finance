<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

class PluggyItem extends Model
{
    public const PROBLEM_EXPIRED = 'expired';

    public const PROBLEM_EXPIRING = 'expiring';

    public const PROBLEM_FAILING = 'failing';

    protected $fillable = [
        'pluggy_connection_id',
        'user_id',
        'pluggy_item_id',
        'connector_id',
        'institution_name',
        'status',
        'execution_status',
        'consent_expires_at',
        'next_auto_sync_at',
        'last_synced_at',
        'revoked_at',
    ];

    protected function casts(): array
    {
        return [
            'connector_id' => 'integer',
            'consent_expires_at' => 'datetime',
            'next_auto_sync_at' => 'datetime',
            'last_synced_at' => 'datetime',
            'revoked_at' => 'datetime',
        ];
    }

    public function connection(): BelongsTo
    {
        return $this->belongsTo(PluggyConnection::class, 'pluggy_connection_id');
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function accountLinks(): HasMany
    {
        return $this->hasMany(PluggyAccountLink::class);
    }

    public function isConsentExpired(): bool
    {
        if (in_array($this->status, ['LOGIN_ERROR', 'USER_AUTHORIZATION_EXPIRED'], true)) {
            return true;
        }

        return $this->consent_expires_at !== null && $this->consent_expires_at->isPast();
    }

    public function isRevoked(): bool
    {
        return $this->revoked_at !== null;
    }

    /** O que impede (ou vai impedir) a atualização, para avisar a pessoa. */
    public function problem(): ?string
    {
        // Pela relação: dentro do model, `$this->connection` é o nome do banco de dados.
        $pluggy = $this->connection()->first();
        if ($this->isRevoked() || $pluggy === null || ! $pluggy->isUsable()) {
            return null;
        }
        if ($this->isConsentExpired()) {
            return self::PROBLEM_EXPIRED;
        }
        if ($this->consent_expires_at?->lte(now()->addDays((int) config('push.connection_warning_days', 7)))) {
            return self::PROBLEM_EXPIRING;
        }

        // Uma falha isolada se resolve sozinha: só avisa depois de um dia parado.
        $stopped = ($this->last_synced_at ?? $this->created_at)->lt(now()->subDay());
        $lastRun = PluggySyncLog::where('pluggy_item_id', $this->id)
            ->where('status', '!=', 'running')
            ->where(fn ($query) => $query->whereNull('error_code')->orWhere('error_code', '!=', 'SYNC_LOCKED'))
            ->latest('id')
            ->value('status');

        return $stopped && $lastRun === 'failed' ? self::PROBLEM_FAILING : null;
    }

    /** Identifica o episódio: o mesmo problema avisa uma vez, um novo avisa de novo. */
    public function problemKey(string $problem): string
    {
        $since = $problem === self::PROBLEM_FAILING ? $this->last_synced_at : $this->consent_expires_at;

        return $problem.':'.($since?->toDateString() ?? 'sem-data');
    }
}
