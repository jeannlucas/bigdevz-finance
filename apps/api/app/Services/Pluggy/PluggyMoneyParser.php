<?php

namespace App\Services\Pluggy;

use InvalidArgumentException;

class PluggyMoneyParser
{
    public const MAX_CENTS = 99999999999999;

    /**
     * Converte string/número decimal exato para centavos inteiros sem usar float.
     *
     * @return array{cents: int, raw_text: string}
     */
    public function parseExact(string|int $rawAmount): array
    {
        $text = trim((string) $rawAmount);
        if ($text === '' || ! preg_match('/^[+-]?\d+(?:\.\d+)?$/', $text)) {
            throw new InvalidArgumentException("Valor monetário inválido: [{$text}]");
        }

        $negative = str_starts_with($text, '-');
        $unsigned = ltrim($text, '+-');
        [$whole, $fraction] = array_pad(explode('.', $unsigned, 2), 2, '');

        if (strlen($fraction) > 2) {
            $extra = substr($fraction, 2);
            if (trim($extra, '0') !== '') {
                throw new InvalidArgumentException("Precisão excedente (>2 casas decimais): [{$text}]");
            }
            $fraction = substr($fraction, 0, 2);
        }

        $fraction = str_pad($fraction, 2, '0');
        $wholeNormalized = ltrim($whole, '0');
        if ($wholeNormalized === '') {
            $wholeNormalized = '0';
        }

        $centsStr = $wholeNormalized.$fraction;
        if (strlen($centsStr) > 15) {
            throw new InvalidArgumentException("Valor monetário excede limite máximo: [{$text}]");
        }

        $cents = (int) $centsStr;
        if ($cents > self::MAX_CENTS) {
            throw new InvalidArgumentException("Valor monetário excede Money::MAX_CENTS: [{$text}]");
        }

        $signedCents = $negative ? -$cents : $cents;

        return [
            'cents' => $signedCents,
            'raw_text' => $text,
        ];
    }
}
