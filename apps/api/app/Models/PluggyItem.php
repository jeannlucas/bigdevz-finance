<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

class PluggyItem extends Model
{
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
}
