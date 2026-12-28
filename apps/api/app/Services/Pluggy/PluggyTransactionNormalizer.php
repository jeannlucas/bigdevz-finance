<?php

namespace App\Services\Pluggy;

use Carbon\CarbonImmutable;
use Throwable;

class PluggyTransactionNormalizer
{
    public function __construct(
        private readonly PluggyMoneyParser $moneyParser,
    ) {}

    /**
     * Normaliza uma transação vinda de GET /v2/transactions para o formato persistível.
     *
     * @param  array<string, mixed>  $tx
     * @return array{
     *   valid: bool,
     *   pluggy_transaction_id: string,
     *   amount_cents: int,
     *   raw_amount_text: string,
     *   currency_code: string,
     *   original_amount_cents: ?int,
     *   original_raw_amount_text: ?string,
     *   original_currency_code: ?string,
     *   brl_conversion_provenance: ?string,
     *   type: string,
     *   posted_at: string,
     *   description: string,
     *   pluggy_status: string,
     *   inbox_status: string,
     *   review_reason: ?string,
     *   metadata_json: array<string, mixed>
     * }
     */
    public function normalize(array $tx): array
    {
        $txId = (string) ($tx['id'] ?? '');
        $description = mb_substr(trim((string) ($tx['description'] ?? 'Movimentação Pluggy')), 0, 255);
        $rawType = strtoupper((string) ($tx['type'] ?? 'DEBIT'));
        $type = $rawType === 'CREDIT' ? 'credit' : 'debit';
        $pluggyStatus = strtoupper((string) ($tx['status'] ?? 'POSTED')) === 'PENDING' ? 'PENDING' : 'POSTED';
        $currencyCode = strtoupper(trim((string) ($tx['currencyCode'] ?? 'BRL')));

        $postedAt = $this->parsePostedDate((string) ($tx['date'] ?? ''));
        if ($txId === '' || $postedAt === null) {
            return [
                'valid' => false,
                'pluggy_transaction_id' => $txId,
                'amount_cents' => 0,
                'raw_amount_text' => '0.00',
                'currency_code' => $currencyCode,
                'original_amount_cents' => null,
                'original_raw_amount_text' => null,
                'original_currency_code' => null,
                'brl_conversion_provenance' => null,
                'type' => $type,
                'posted_at' => CarbonImmutable::now('America/Sao_Paulo')->toDateString(),
                'description' => $description !== '' ? $description : 'Movimentação Pluggy',
                'pluggy_status' => $pluggyStatus,
                'inbox_status' => 'review',
                'review_reason' => 'invalid_payload',
                'metadata_json' => ['raw_status' => $tx['status'] ?? null],
            ];
        }

        $rawAmount = $tx['amount'] ?? null;
        $rawAmountInAccountCurrency = $tx['amountInAccountCurrency'] ?? null;

        try {
            $parsedPrimary = $this->moneyParser->parseExact(is_scalar($rawAmount) ? (string) $rawAmount : '');
        } catch (Throwable $e) {
            return [
                'valid' => true,
                'pluggy_transaction_id' => $txId,
                'amount_cents' => 0,
                'raw_amount_text' => is_scalar($rawAmount) ? (string) $rawAmount : '0',
                'currency_code' => $currencyCode,
                'original_amount_cents' => null,
                'original_raw_amount_text' => null,
                'original_currency_code' => $currencyCode !== 'BRL' ? $currencyCode : null,
                'brl_conversion_provenance' => null,
                'type' => $type,
                'posted_at' => $postedAt,
                'description' => $description !== '' ? $description : 'Movimentação Pluggy',
                'pluggy_status' => $pluggyStatus,
                'inbox_status' => 'review',
                'review_reason' => 'invalid_amount_precision',
                'metadata_json' => ['parser_error' => $e->getMessage()],
            ];
        }

        $inboxStatus = 'pending';
        $reviewReason = null;
        $amountCents = abs($parsedPrimary['cents']);
        $rawAmountText = $parsedPrimary['raw_text'];
        $originalAmountCents = null;
        $originalRawAmountText = null;
        $originalCurrencyCode = null;
        $brlConversionProvenance = null;

        if ($currencyCode !== 'BRL') {
            $originalAmountCents = abs($parsedPrimary['cents']);
            $originalRawAmountText = $parsedPrimary['raw_text'];
            $originalCurrencyCode = $currencyCode;
            $inboxStatus = 'review';
            $reviewReason = 'unsupported_currency';

            if (is_scalar($rawAmountInAccountCurrency) && trim((string) $rawAmountInAccountCurrency) !== '') {
                try {
                    $parsedBrl = $this->moneyParser->parseExact((string) $rawAmountInAccountCurrency);
                    $amountCents = abs($parsedBrl['cents']);
                    $rawAmountText = $parsedBrl['raw_text'];
                    $brlConversionProvenance = 'pluggy_amount_in_account_currency';
                } catch (Throwable) {
                    $brlConversionProvenance = 'pluggy_amount_in_account_currency_invalid';
                }
            }
        }

        return [
            'valid' => true,
            'pluggy_transaction_id' => $txId,
            'amount_cents' => $amountCents,
            'raw_amount_text' => $rawAmountText,
            'currency_code' => $currencyCode === 'BRL' ? 'BRL' : ($brlConversionProvenance === 'pluggy_amount_in_account_currency' ? 'BRL' : $currencyCode),
            'original_amount_cents' => $originalAmountCents,
            'original_raw_amount_text' => $originalRawAmountText,
            'original_currency_code' => $originalCurrencyCode,
            'brl_conversion_provenance' => $brlConversionProvenance,
            'type' => $type,
            'posted_at' => $postedAt,
            'description' => $description !== '' ? $description : 'Movimentação Pluggy',
            'pluggy_status' => $pluggyStatus,
            'inbox_status' => $inboxStatus,
            'review_reason' => $reviewReason,
            'metadata_json' => [
                'category' => $tx['category'] ?? null,
                'paymentData' => $tx['paymentData'] ?? null,
                'creditCardMetadata' => $tx['creditCardMetadata'] ?? null,
            ],
        ];
    }

    private function parsePostedDate(string $rawDate): ?string
    {
        $trimmed = trim($rawDate);
        if ($trimmed === '') {
            return null;
        }

        try {
            return CarbonImmutable::parse($trimmed)
                ->setTimezone('America/Sao_Paulo')
                ->toDateString();
        } catch (Throwable) {
            return null;
        }
    }
}
