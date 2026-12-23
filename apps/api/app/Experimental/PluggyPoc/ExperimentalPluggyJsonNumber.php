<?php

namespace App\Experimental\PluggyPoc;

/**
 * Literal numérico JSON, preservado sem conversão para ponto flutuante.
 */
final readonly class ExperimentalPluggyJsonNumber
{
    public function __construct(public string $literal) {}
}
