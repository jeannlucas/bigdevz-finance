<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/**
 * Movimentação efetivada da conta: entrada de recebimento, saída de
 * pagamento, transferência entre contas, ou compensação de estorno.
 */
class AccountMovement extends Model
{
    protected $fillable = [
        'account_id',
        'receipt_id',
        'receipt_reversal_id',
        'payment_id',
        'payment_reversal_id',
        'transfer_id',
        'transfer_reversal_id',
        'category_id',
        'wise_conversion_id',
        'amount_cents',
        'effective_date',
    ];

    protected function casts(): array
    {
        return [
            'amount_cents' => 'integer',
            'effective_date' => 'date:Y-m-d',
            'category_id' => 'integer',
        ];
    }

    /** @return BelongsTo<Category, $this> */
    public function category(): BelongsTo
    {
        return $this->belongsTo(Category::class);
    }

    /** @return BelongsTo<Account, $this> */
    public function account(): BelongsTo
    {
        return $this->belongsTo(Account::class);
    }

    /** @return BelongsTo<Receipt, $this> */
    public function receipt(): BelongsTo
    {
        return $this->belongsTo(Receipt::class);
    }

    /** @return BelongsTo<ReceiptReversal, $this> */
    public function receiptReversal(): BelongsTo
    {
        return $this->belongsTo(ReceiptReversal::class);
    }

    /** @return BelongsTo<Payment, $this> */
    public function payment(): BelongsTo
    {
        return $this->belongsTo(Payment::class);
    }

    /** @return BelongsTo<PaymentReversal, $this> */
    public function paymentReversal(): BelongsTo
    {
        return $this->belongsTo(PaymentReversal::class);
    }

    /** @return BelongsTo<Transfer, $this> */
    public function transfer(): BelongsTo
    {
        return $this->belongsTo(Transfer::class);
    }

    /** @return BelongsTo<TransferReversal, $this> */
    public function transferReversal(): BelongsTo
    {
        return $this->belongsTo(TransferReversal::class);
    }

    public function isCredit(): bool
    {
        return $this->amount_cents > 0;
    }

    public function isDebit(): bool
    {
        return $this->amount_cents < 0;
    }

    /**
     * Lado em que a movimentação conta: `internal` só muda de lugar dentro do
     * espaço. O estorno fica no lado do lançamento original e abate o valor.
     * Regra repetida em SQL em SpaceOverview.
     */
    public function flow(): string
    {
        $transfer = $this->transfer ?? $this->transferReversal?->transfer;

        return match (true) {
            $this->wise_conversion_id !== null, $transfer !== null && ! $transfer->isCrossSpace() => 'internal',
            $this->receipt_id !== null, $this->receipt_reversal_id !== null => 'in',
            $this->payment_id !== null, $this->payment_reversal_id !== null => 'out',
            $this->transfer_reversal_id !== null => $this->amount_cents > 0 ? 'out' : 'in',
            default => $this->amount_cents < 0 ? 'out' : 'in',
        };
    }
}
