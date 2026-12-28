<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

class PluggyConnection extends Model
{
    protected $fillable = [
        'user_id',
        'label',
        'client_id_encrypted',
        'client_secret_encrypted',
        'credentials_version',
        'encryption_key_version',
        'is_active',
        'last_validated_at',
        'last_error_code',
        'disabled_at',
        'revoked_at',
    ];

    protected $hidden = [
        'client_id_encrypted',
        'client_secret_encrypted',
    ];

    protected function casts(): array
    {
        return [
            'is_active' => 'boolean',
            'credentials_version' => 'integer',
            'encryption_key_version' => 'integer',
            'last_validated_at' => 'datetime',
            'disabled_at' => 'datetime',
            'revoked_at' => 'datetime',
        ];
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function items(): HasMany
    {
        return $this->hasMany(PluggyItem::class);
    }

    public function syncLogs(): HasMany
    {
        return $this->hasMany(PluggySyncLog::class);
    }

    public function isUsable(): bool
    {
        return $this->is_active && $this->revoked_at === null && $this->client_id_encrypted !== null && $this->client_secret_encrypted !== null;
    }
}
