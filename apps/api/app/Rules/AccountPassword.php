<?php

namespace App\Rules;

use Closure;
use Illuminate\Contracts\Validation\ValidationRule;

/** Regra única para toda senha escolhida por uma pessoa. */
class AccountPassword implements ValidationRule
{
    public function validate(string $attribute, mixed $value, Closure $fail): void
    {
        if (mb_strlen($value) < 8 || preg_match('/\p{L}/u', $value) !== 1) {
            $fail('Use pelo menos 8 caracteres e inclua uma letra.');
        } elseif (strlen($value) > 72 || str_contains($value, "\0")) {
            $fail('A senha deve ter até 72 bytes e não pode conter caracteres nulos.');
        }
    }
}
