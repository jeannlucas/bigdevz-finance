<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class TransferReconciliationLink extends Model
{
    protected $fillable = [
        'space_id',
        'transfer_id',
        'imported_transaction_id',
        'leg_role',
    ];

    public function space(): BelongsTo
    {
        return $this->belongsTo(Space::class);
    }

    public function transfer(): BelongsTo
    {
        return $this->belongsTo(Transfer::class);
    }

    public function importedTransaction(): BelongsTo
    {
        return $this->belongsTo(PluggyImportedTransaction::class, 'imported_transaction_id');
    }
}
