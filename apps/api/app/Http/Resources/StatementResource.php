<?php

namespace App\Http\Resources;

use App\Domain\Receivables\Money;
use App\Models\AccountMovement;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** @mixin AccountMovement */
class StatementResource extends JsonResource
{
    public function toArray(Request $request): array
    {
        $direction = $this->amount_cents >= 0 ? 'credit' : 'debit';
        $type = $this->resolveType();
        $description = $this->resolveDescription($type);
        $installment = ($this->receipt ?? $this->receiptReversal?->receipt)?->installment;
        $payable = ($this->payment ?? $this->paymentReversal?->payment)?->payable;
        $transfer = $this->transfer ?? $this->transferReversal?->transfer;
        $category = $this->category ?? $installment?->agreement?->category ?? $payable?->category;

        return [
            'id' => $this->id,
            'account_id' => $this->account_id,
            'account_name' => $this->account?->name ?? 'Conta',
            'category_id' => $category?->id,
            'category' => $category ? new CategoryResource($category) : null,
            'effective_date' => $this->effective_date->toDateString(),
            'amount' => Money::fromCents(abs($this->amount_cents)),
            'raw_amount_cents' => $this->amount_cents,
            'direction' => $direction,
            'type' => $type,
            'description' => $description,
            // Nome do cadastro, sem o tipo da movimentação na frente.
            'name' => $installment?->agreement?->description ?? $payable?->description,
            'flow' => $this->flow(),
            'payable_id' => $payable?->id,
            'agreement_id' => $installment?->agreement_id,
            'installment_id' => $installment?->id,
            'transfer_id' => $transfer?->id,
            'counterpart_name' => $this->counterpartName(),
            'created_at' => $this->created_at?->toIso8601String(),
        ];
    }

    /** A outra conta da transferência, vista a partir desta. */
    private function counterpartName(): ?string
    {
        $transfer = $this->transfer ?? $this->transferReversal;
        if ($transfer === null) {
            return null;
        }

        return $transfer->source_account_id === $this->account_id
            ? $transfer->destinationAccount?->name
            : $transfer->sourceAccount?->name;
    }

    private function resolveType(): string
    {
        if ($this->receipt_id) {
            return 'receipt';
        }
        if ($this->receipt_reversal_id) {
            return 'receipt_reversal';
        }
        if ($this->payment_id) {
            return 'payment';
        }
        if ($this->payment_reversal_id) {
            return 'payment_reversal';
        }
        if ($this->transfer_id) {
            return 'transfer';
        }
        if ($this->transfer_reversal_id) {
            return 'transfer_reversal';
        }

        if ($this->wise_conversion_id) {
            return 'wise_conversion';
        }

        return 'movement';
    }

    private function resolveDescription(string $type): string
    {
        return match ($type) {
            'receipt' => $this->receipt?->installment?->agreement?->description
                ? 'Recebimento: '.$this->receipt->installment->agreement->description
                : 'Recebimento',
            'receipt_reversal' => $this->receiptReversal?->reason
                ? 'Estorno de recebimento: '.$this->receiptReversal->reason
                : 'Estorno de recebimento',
            'payment' => $this->payment?->payable?->description
                ? 'Pagamento: '.$this->payment->payable->description
                : 'Pagamento',
            'payment_reversal' => $this->paymentReversal?->reason
                ? 'Estorno de pagamento: '.$this->paymentReversal->reason
                : 'Estorno de pagamento',
            'transfer' => $this->amount_cents < 0
                ? 'Transferência para '.($this->transfer?->destinationAccount?->name ?? 'conta').($this->transfer?->isCrossSpace() && $this->transfer?->destinationSpace ? ' ('.$this->transfer->destinationSpace->name.')' : '')
                : 'Transferência de '.($this->transfer?->sourceAccount?->name ?? 'conta').($this->transfer?->isCrossSpace() && $this->transfer?->space ? ' ('.$this->transfer->space->name.')' : ''),
            'transfer_reversal' => $this->amount_cents > 0
                ? 'Estorno de transferência para '.($this->transferReversal?->destinationAccount?->name ?? 'conta').($this->transferReversal?->destinationSpace && $this->transferReversal?->destination_space_id !== $this->transferReversal?->space_id ? ' ('.$this->transferReversal->destinationSpace->name.')' : '').': '.$this->transferReversal?->reason
                : 'Estorno de transferência de '.($this->transferReversal?->sourceAccount?->name ?? 'conta').($this->transferReversal?->space && $this->transferReversal?->destination_space_id !== $this->transferReversal?->space_id ? ' ('.$this->transferReversal->space->name.')' : '').': '.$this->transferReversal?->reason,
            'wise_conversion' => 'Conversão de moeda Wise',
            default => 'Movimentação financeira',
        };
    }
}
