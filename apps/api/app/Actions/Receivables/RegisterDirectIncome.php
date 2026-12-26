<?php

namespace App\Actions\Receivables;

use App\Domain\Receivables\Money;
use App\Models\Space;
use App\Models\User;

/**
 * Registra uma receita já recebida: conta a receber avulsa e recebimento
 * total na mesma transação, com uma única Idempotency-Key.
 */
class RegisterDirectIncome
{
    public function __construct(
        private readonly IdempotentOperations $keys,
        private readonly CreateAgreement $create,
        private readonly ReceiveInstallment $receive,
    ) {}

    /** @param array<string, mixed> $data */
    public static function fingerprint(Space $space, array $data): string
    {
        ksort($data);

        return IdempotentOperations::fingerprint(IdempotentOperations::RECEIPT, $space->id, ['direct_income' => $data]);
    }

    /** @param array{account_id: int, amount: string, received_on: string, description: string, category_id?: ?int} $data */
    public function handle(User $user, Space $space, array $data, string $key, string $fingerprint): KeyedResult
    {
        return $this->keys->run($user, $space, $key, IdempotentOperations::RECEIPT, $fingerprint, function () use ($user, $space, $data, $key, $fingerprint) {
            $space->ensureDateNotClosed($data['received_on'], 'registro de receita recebida');

            $agreement = $this->create->handle(
                $space, $data['description'], $data['amount'], 1, $data['received_on'],
                isset($data['category_id']) ? (int) $data['category_id'] : null,
            );
            $agreement->update(['is_direct_income' => true]);

            return $this->receive->apply(
                $user, $space, $agreement->installments()->sole()->id, (int) $data['account_id'],
                Money::toCents($data['amount']), $data['received_on'], $key, $fingerprint,
            );
        });
    }
}
