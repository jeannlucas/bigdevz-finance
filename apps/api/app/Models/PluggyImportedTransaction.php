<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class PluggyImportedTransaction extends Model
{
    protected $fillable = [
        'space_id',
        'account_id',
        'card_id',
        'pluggy_account_link_id',
        'external_identity_id',
        'pluggy_transaction_id',
        'amount_cents',
        'raw_amount_text',
        'currency_code',
        'original_amount_cents',
        'original_raw_amount_text',
        'original_currency_code',
        'brl_conversion_provenance',
        'type',
        'posted_at',
        'description',
        'pluggy_status',
        'inbox_status',
        'review_reason',
        'reconciled_transaction_id',
        'possible_duplicate_of_movement_id',
        'possible_transfer_tx_id',
        'metadata_json',
    ];

    protected function casts(): array
    {
        return [
            'amount_cents' => 'integer',
            'original_amount_cents' => 'integer',
            'posted_at' => 'date',
            'metadata_json' => 'array',
        ];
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

    public function accountLink(): BelongsTo
    {
        return $this->belongsTo(PluggyAccountLink::class, 'pluggy_account_link_id');
    }

    public function externalIdentity(): BelongsTo
    {
        return $this->belongsTo(ExternalTransactionIdentity::class, 'external_identity_id');
    }

    public function reconciledTransaction(): BelongsTo
    {
        return $this->belongsTo(ReconciledTransaction::class);
    }

    public function isEligibleForSettlement(): bool
    {
        return $this->pluggy_status === 'POSTED'
            && $this->inbox_status === 'pending'
            && $this->currency_code === 'BRL'
            && $this->review_reason === null;
    }
}
