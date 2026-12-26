<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class ExternalTransactionIdentity extends Model
{
    protected $fillable = [
        'space_id',
        'account_id',
        'card_id',
        'provider',
        'external_tx_id',
        'fingerprint_hash',
        'status',
        'reconciled_transaction_id',
    ];

    public function space(): BelongsTo
    {
        return $this->belongsTo(Space::class);
    }

    public function reconciledTransaction(): BelongsTo
    {
        return $this->belongsTo(ReconciledTransaction::class);
    }
}
