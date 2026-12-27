<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

class PluggyAccountLink extends Model
{
    protected $fillable = [
        'pluggy_item_id',
        'user_id',
        'space_id',
        'account_id',
        'card_id',
        'pluggy_account_id',
        'pluggy_account_name',
        'pluggy_account_type',
        'pluggy_account_subtype',
        'external_balance_cents',
        'external_balance_at',
        'import_from_date',
        'last_imported_tx_date',
        'last_cursor',
        'is_active',
        'set_opening_balance',
    ];

    protected function casts(): array
    {
        return [
            'external_balance_cents' => 'integer',
            'external_balance_at' => 'datetime',
            'import_from_date' => 'date',
            'last_imported_tx_date' => 'date',
            'is_active' => 'boolean',
            'set_opening_balance' => 'boolean',
        ];
    }

    public function item(): BelongsTo
    {
        return $this->belongsTo(PluggyItem::class, 'pluggy_item_id');
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function space(): BelongsTo
    {
        return $this->belongsTo(Space::class);
    }

    public function account(): BelongsTo
    {
        return $this->belongsTo(Account::class);
    }

    public function card(): BelongsTo
    {
        return $this->belongsTo(Card::class);
    }

    public function importedTransactions(): HasMany
    {
        return $this->hasMany(PluggyImportedTransaction::class);
    }
}
