<?php

namespace App\Experimental\PluggyPoc;

use App\Domain\Receivables\Money;

/**
 * Parser monetário experimental para a POC Meu Pluggy BYOC.
 * Preserva exatidão decimal via BCMath, sem qualquer uso de float, e aplica quarentena conservadora.
 */
final class ExperimentalPluggyMoneyParser
{
    private const MAX_INPUT_LENGTH = 64;

    private const MAX_EXPONENT_ABS = 20;

    public function parseToCents(mixed $rawAmount, string $currencyCode = 'BRL'): array
    {
        if ($currencyCode !== 'BRL') {
            return [
                'ok' => false,
                'reason' => 'unsupported_currency',
                'currency' => $currencyCode,
            ];
        }

        if (is_float($rawAmount)) {
            return [
                'ok' => false,
                'reason' => 'float_input_forbidden',
            ];
        }

        if (is_int($rawAmount)) {
            $normalized = (string) $rawAmount.'.00';
        } elseif (is_string($rawAmount)) {
            $trimmed = trim($rawAmount);
            if ($trimmed === '' || strlen($trimmed) > self::MAX_INPUT_LENGTH) {
                return ['ok' => false, 'reason' => 'malformed_amount'];
            }

            if (! preg_match('/^[+-]?(?:\d+(?:\.\d+)?|\.\d+)(?:[eE][+-]?\d+)?$/', $trimmed)) {
                return ['ok' => false, 'reason' => 'malformed_amount'];
            }

            $normalized = $this->expandScientificNotation($trimmed);
            if ($normalized === null) {
                return ['ok' => false, 'reason' => 'excessive_exponent'];
            }
        } else {
            return ['ok' => false, 'reason' => 'malformed_amount'];
        }

        if (str_contains($normalized, '.')) {
            [, $frac] = explode('.', $normalized, 2);
            if (strlen($frac) > 2 && preg_match('/[1-9]/', substr($frac, 2))) {
                return ['ok' => false, 'reason' => 'excessive_precision', 'raw' => $normalized];
            }
        }

        $centsStr = bcmul($normalized, '100', 0);
        if (bccomp($centsStr, (string) Money::MAX_CENTS, 0) > 0 || bccomp($centsStr, '-'.Money::MAX_CENTS, 0) < 0) {
            return ['ok' => false, 'reason' => 'exceeds_max_cents', 'raw' => $normalized];
        }

        return [
            'ok' => true,
            'cents' => (int) $centsStr,
            'canonical' => Money::fromCents((int) $centsStr),
        ];
    }

    private function expandScientificNotation(string $input): ?string
    {
        if (stripos($input, 'e') === false) {
            return $input;
        }

        [$mantissa, $expPart] = preg_split('/[eE]/', $input, 2);
        $exp = (int) $expPart;

        if (abs($exp) > self::MAX_EXPONENT_ABS) {
            return null;
        }

        $sign = '';
        if (str_starts_with($mantissa, '-')) {
            $sign = '-';
            $mantissa = substr($mantissa, 1);
        } elseif (str_starts_with($mantissa, '+')) {
            $mantissa = substr($mantissa, 1);
        }

        if (str_contains($mantissa, '.')) {
            [$intPart, $fracPart] = explode('.', $mantissa, 2);
        } else {
            $intPart = $mantissa;
            $fracPart = '';
        }

        $digits = $intPart.$fracPart;
        $decimalPos = strlen($intPart) + $exp;

        if ($decimalPos <= 0) {
            $result = '0.'.str_repeat('0', abs($decimalPos)).$digits;
        } elseif ($decimalPos >= strlen($digits)) {
            $result = $digits.str_repeat('0', $decimalPos - strlen($digits));
        } else {
            $result = substr($digits, 0, $decimalPos).'.'.substr($digits, $decimalPos);
        }

        return $sign.$result;
    }
}
