<?php

namespace App\Experimental\PluggyPoc;

use Illuminate\Http\Client\Response;

/**
 * Contrato de transporte exclusivamente simulado para a POC Meu Pluggy BYOC.
 */
interface ExperimentalPluggyTransportInterface
{
    public function send(string $method, string $url, array $data = [], array $headers = []): Response;
}
