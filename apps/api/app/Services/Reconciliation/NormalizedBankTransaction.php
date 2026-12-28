<?php

namespace App\Services\Reconciliation;

final readonly class NormalizedBankTransaction
{
    public function __construct(
        public string $externalId,
        public string $type,
        public int $amountCents,
        public string $postedAt,
        public string $memo,
    ) {}
}
