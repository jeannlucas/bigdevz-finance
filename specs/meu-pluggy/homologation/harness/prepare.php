<?php

declare(strict_types=1);

use BigDevZ\Homologation\Pluggy\HomologationCredentialVault;
use BigDevZ\Homologation\Pluggy\HomologationResponseValidator;

ini_set('zend.exception_ignore_args', '1');
ini_set('display_errors', '0');
ini_set('log_errors', '0');

if (PHP_SAPI !== 'cli' || ! stream_isatty(STDIN) || ! stream_isatty(STDOUT) || ! stream_isatty(STDERR)) {
    fwrite(STDERR, "TTY_REQUIRED\n");
    exit(1);
}

$check = proc_open(['/bin/stty', '-a'], [0 => STDIN, 1 => ['pipe', 'w'], 2 => ['file', '/dev/null', 'w']], $pipes);
if (! is_resource($check)) {
    fwrite(STDERR, "TTY_REQUIRED\n");
    exit(1);
}
$ttyState = stream_get_contents($pipes[1]);
fclose($pipes[1]);
if (proc_close($check) !== 0 || ! preg_match('/(?:^|[;\s])-echo(?:[;\s]|$)/', $ttyState)) {
    fwrite(STDERR, "TTY_PROTECTION_REQUIRED\n");
    exit(1);
}

require_once __DIR__.'/HomologationCredentialVault.php';
require_once __DIR__.'/HomologationResponseValidator.php';

function readProtected(string $label): string
{
    fwrite(STDERR, $label.': ');
    $line = fgets(STDIN, 4098);
    fwrite(STDERR, "\n");
    if ($line === false || ! str_ends_with($line, "\n") || strlen($line) > 4097) {
        throw new RuntimeException('INPUT_CANCELLED');
    }

    return rtrim($line, "\r\n");
}

$vault = null;
$exit = 1;
try {
    fwrite(STDERR, "Ensaio local sem rede. Use somente dados sintéticos.\n");
    fwrite(STDERR, "Limites previstos: 1 Item, 1 conta, 10 requisições, 2 páginas, 15000 ms, 1 MiB, zero retries.\n");
    if (readProtected('Digite SIM para confirmar o ensaio') !== 'SIM') {
        throw new RuntimeException('INPUT_CANCELLED');
    }

    $vault = new HomologationCredentialVault(
        readProtected('Client ID sintético'),
        readProtected('Client Secret sintético'),
        readProtected('Item ID sintético autorizado'),
        readProtected('Account ID sintético selecionado'),
    );
    if (! HomologationResponseValidator::isIdentifier($vault->itemId()) || ! HomologationResponseValidator::isIdentifier($vault->accountId())) {
        throw new RuntimeException('INVALID_SELECTION');
    }

    echo "{\"status\":\"PREPARATION_ONLY\",\"requests_made\":0,\"persisted_records\":0}\n";
    $exit = 0;
} catch (Throwable) {
    fwrite(STDERR, "INPUT_REJECTED\n");
} finally {
    $vault?->wipe();
}
exit($exit);
