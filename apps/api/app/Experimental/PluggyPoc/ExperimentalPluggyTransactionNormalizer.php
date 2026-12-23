<?php

namespace App\Experimental\PluggyPoc;

use App\Services\Reconciliation\NormalizedBankTransaction;
use DateTimeImmutable;
use DateTimeZone;

/**
 * Normalizador experimental de transações Meu Pluggy para o DTO do motor genérico.
 * Não executa contabilização financeira.
 */
final class ExperimentalPluggyTransactionNormalizer
{
    private const TARGET_TIMEZONE = 'America/Sao_Paulo';

    public function __construct(
        private readonly ExperimentalPluggyMoneyParser $moneyParser = new ExperimentalPluggyMoneyParser,
    ) {}

    public function normalize(array $rawTx, string $itemId): array
    {
        $conflictReview = ($rawTx['_experimental_conflict_review'] ?? false) === true;
        $result = $this->normalizeObservation($rawTx, $itemId, $conflictReview);

        if ($conflictReview && ! $result['ok']) {
            return $result + [
                'conflict_review' => true,
                'needs_human_review' => true,
                'apt_for_settlement' => false,
            ];
        }

        return $result;
    }

    private function normalizeObservation(array $rawTx, string $itemId, bool $conflictReview): array
    {
        $id = $rawTx['id'] ?? null;
        $accountId = $rawTx['accountId'] ?? null;
        $dateRaw = $rawTx['date'] ?? null;
        $description = (string) ($rawTx['description'] ?? '');
        $type = strtoupper((string) ($rawTx['type'] ?? ''));
        $statusRaw = $rawTx['status'] ?? null;
        $currencyRaw = $rawTx['currencyCode'] ?? null;

        if (! is_string($statusRaw) || trim($statusRaw) === '') {
            return ['ok' => false, 'reason' => 'missing_status'];
        }

        if (! is_string($currencyRaw) || trim($currencyRaw) === '') {
            return ['ok' => false, 'reason' => 'missing_currency_code'];
        }

        $status = strtoupper(trim($statusRaw));
        $currency = strtoupper(trim($currencyRaw));
        $providerId = $rawTx['providerId'] ?? null;

        if (! is_string($id) || $id === '' || ! is_string($accountId) || $accountId === '' || ! is_string($dateRaw) || trim($dateRaw) === '') {
            return ['ok' => false, 'reason' => 'missing_required_fields'];
        }

        if (! array_key_exists('amount', $rawTx)) {
            return ['ok' => false, 'reason' => 'missing_amount'];
        }

        $parsedDate = $this->parseTransactionDate($dateRaw);
        if (! $parsedDate['ok']) {
            return ['ok' => false, 'reason' => $parsedDate['reason']];
        }

        $parsedMoney = $this->moneyParser->parseToCents($rawTx['amount'], $currency);
        if (! $parsedMoney['ok']) {
            return ['ok' => false, 'reason' => $parsedMoney['reason']];
        }

        $cents = $parsedMoney['cents'];
        if ($cents === 0) {
            return ['ok' => false, 'reason' => 'zero_amount'];
        }

        if (! in_array($type, ['CREDIT', 'DEBIT'], true)) {
            return ['ok' => false, 'reason' => 'unknown_transaction_type'];
        }

        if (! in_array($status, ['PENDING', 'POSTED'], true)) {
            return ['ok' => false, 'reason' => 'unknown_status'];
        }

        $postedAt = $parsedDate['posted_at'];
        $absCents = abs($cents);
        $normalizedType = $type === 'CREDIT' ? 'credit' : 'debit';

        $isTransferCandidate = $this->isTransferCandidate($rawTx);
        $dayShifted = $parsedDate['day_shifted'] ?? false;
        $needsHumanReview = ($providerId === null || $providerId === '')
            || $isTransferCandidate
            || $status !== 'POSTED'
            || $dayShifted
            || $conflictReview;
        $aptForSettlement = $status === 'POSTED' && ! $needsHumanReview;

        $dto = new NormalizedBankTransaction(
            externalId: $id,
            amountCents: $absCents,
            type: $normalizedType,
            postedAt: $postedAt,
            memo: $description,
        );

        return [
            'ok' => true,
            'dto' => $dto,
            'classification' => $isTransferCandidate ? 'transfer_candidate' : $normalizedType,
            'status' => $status,
            'apt_for_settlement' => $aptForSettlement,
            'needs_human_review' => $needsHumanReview,
            'conflict_review' => $conflictReview,
            'temporal' => [
                'raw_date' => $dateRaw,
                'original_date' => $parsedDate['original_date'] ?? $postedAt,
                'posted_at' => $postedAt,
                'timezone_applied' => $parsedDate['timezone_applied'],
                'day_shifted' => $dayShifted,
                'real_semantics' => $dayShifted ? 'PENDING_REAL_VALIDATION' : 'CIVIL_OR_PRESERVED',
            ],
            'identity' => [
                'observation_id' => $id,
                'provider_id' => $providerId,
                'account_id' => $accountId,
                'item_id' => $itemId,
                'ambiguous_identity' => $providerId === null || $providerId === '',
            ],
        ];
    }

    private function parseTransactionDate(string $dateRaw): array
    {
        $trimmed = trim($dateRaw);

        // Data civil pura: YYYY-MM-DD
        if (preg_match('/^\d{4}-\d{2}-\d{2}$/', $trimmed)) {
            $dt = DateTimeImmutable::createFromFormat('!Y-m-d', $trimmed, new DateTimeZone(self::TARGET_TIMEZONE));
            $errors = DateTimeImmutable::getLastErrors();
            if ($dt === false || ($errors !== false && ($errors['warning_count'] > 0 || $errors['error_count'] > 0))) {
                return ['ok' => false, 'reason' => 'invalid_date'];
            }

            return [
                'ok' => true,
                'posted_at' => $dt->format('Y-m-d'),
                'timezone_applied' => self::TARGET_TIMEZONE.' (civil)',
            ];
        }

        // Timestamp ISO 8601 com offset ou Z
        if (preg_match('/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(Z|[+-]\d{2}:\d{2})$/', $trimmed, $matches)) {
            $offset = $matches[1];
            if ($offset !== 'Z') {
                $offsetHour = (int) substr($offset, 1, 2);
                $offsetMin = (int) substr($offset, 4, 2);
                if ($offsetHour > 23 || $offsetMin > 59) {
                    return ['ok' => false, 'reason' => 'invalid_timezone_offset'];
                }
            }

            $withoutFrac = preg_replace('/\.\d+(?=Z|[+-]\d{2}:\d{2}$)/', '', $trimmed);
            $dt = DateTimeImmutable::createFromFormat('Y-m-d\TH:i:sP', $withoutFrac);
            $errors = DateTimeImmutable::getLastErrors();
            if ($dt === false || ($errors !== false && ($errors['warning_count'] > 0 || $errors['error_count'] > 0))) {
                return ['ok' => false, 'reason' => 'invalid_date'];
            }

            $originalDate = $dt->format('Y-m-d');
            $local = $dt->setTimezone(new DateTimeZone(self::TARGET_TIMEZONE));
            $localDate = $local->format('Y-m-d');

            return [
                'ok' => true,
                'original_date' => $originalDate,
                'posted_at' => $localDate,
                'day_shifted' => $originalDate !== $localDate,
                'timezone_applied' => self::TARGET_TIMEZONE,
            ];
        }

        return ['ok' => false, 'reason' => 'invalid_date_format'];
    }

    /**
     * Classificação conservadora de transferência: nunca infere transferência entre contas próprias
     * apenas por descrição textual; exige sinalização explícita de categoria/operação ou contraparte,
     * mantendo sempre para revisão humana.
     */
    private function isTransferCandidate(array $rawTx): bool
    {
        $category = mb_strtolower((string) ($rawTx['category'] ?? ''));
        $operationType = mb_strtolower((string) ($rawTx['operationType'] ?? ''));
        $paymentData = is_array($rawTx['paymentData'] ?? null) ? $rawTx['paymentData'] : [];
        $sameOwnership = (bool) ($rawTx['_internal_same_ownership_hint'] ?? false);

        if ($sameOwnership) {
            return true;
        }

        if (in_array($operationType, ['pix', 'ted', 'doc', 'transfer'], true) && ! empty($paymentData)) {
            return true;
        }

        return str_contains($category, 'transfer') || str_contains($category, 'same_ownership');
    }
}
