<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class PluggySyncLog extends Model
{
    protected $fillable = [
        'pluggy_connection_id',
        'user_id',
        'pluggy_item_id',
        'trigger',
        'status',
        'accounts_updated',
        'transactions_imported',
        'pending_count',
        'review_count',
        'error_code',
        'error_message',
        'diagnostics_json',
        'started_at',
        'finished_at',
    ];

    protected function casts(): array
    {
        return [
            'accounts_updated' => 'integer',
            'transactions_imported' => 'integer',
            'pending_count' => 'integer',
            'review_count' => 'integer',
            'diagnostics_json' => 'array',
            'started_at' => 'datetime',
            'finished_at' => 'datetime',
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

    public function item(): BelongsTo
    {
        return $this->belongsTo(PluggyItem::class, 'pluggy_item_id');
    }
}
