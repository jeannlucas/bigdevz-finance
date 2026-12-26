<?php

declare(strict_types=1);

use BigDevZ\Homologation\Pluggy\HomologationLoopbackHttps;

require_once __DIR__.'/../harness/HomologationBudgetAndPolicy.php';

if (($argv[1] ?? null) === 'server') {
    [$certificate, $key, $mode] = array_slice($argv, 2);
    $context = stream_context_create(['ssl' => ['local_cert' => $certificate, 'local_pk' => $key]]);
    $server = stream_socket_server('tcp://127.0.0.1:0', $errno, $errstr, STREAM_SERVER_BIND | STREAM_SERVER_LISTEN, $context);
    echo explode(':', stream_socket_get_name($server, false))[1]."\n";
    $peer = @stream_socket_accept($server, 4);
    if ($peer === false || @stream_socket_enable_crypto($peer, true, STREAM_CRYPTO_METHOD_TLS_SERVER) !== true) {
        exit;
    }
    stream_set_timeout($peer, 2);
    while (($line = fgets($peer)) !== false && trim($line) !== '') {
    }
    if ($mode === 'delay') {
        usleep(300000);
    }

    $status = match ($mode) {
        'redirect-local', 'redirect-other' => 302,
        'error-large' => 503,
        'error-client-large' => 429,
        default => 200,
    };
    $headers = "HTTP/1.0 $status Test\r\nConnection: close\r\n";
    if ($status === 302) {
        $destination = $mode === 'redirect-local' ? '/other' : 'https://127.0.0.2:'.explode(':', stream_socket_get_name($server, false))[1].'/other';
        $headers .= "Location: $destination\r\n";
    }
    if ($mode === 'compressed') {
        $headers .= "Content-Encoding: gzip\r\n";
    }
    @fwrite($peer, $headers."\r\n");

    $limit = 1048576;
    $bytes = match ($mode) {
        'below' => $limit - 1,
        'exact' => $limit,
        'oversize', 'error-large', 'error-client-large' => $limit * 8,
        default => 8,
    };
    if ($mode === 'compressed') {
        @fwrite($peer, gzencode(str_repeat('a', $limit + 1)));
    } elseif ($status !== 302) {
        $sent = 0;
        while ($sent < $bytes) {
            $written = @fwrite($peer, str_repeat('a', min(16384, $bytes - $sent)));
            if ($written === false || $written === 0) {
                echo "STOPPED\n";
                break;
            }
            $sent += $written;
            if ($bytes > $limit) {
                usleep(2000);
            }
        }
    }
    fclose($peer);
    if ($status === 302) {
        $second = @stream_socket_accept($server, 1);
        echo $second === false ? "NO_REDIRECT\n" : "UNEXPECTED_REDIRECT\n";
    }
    exit;
}

$client = __DIR__.'/../harness/HomologationLoopbackHttps.php';
if (! is_file($client)) {
    fwrite(STDERR, "FAIL transporte TLS local ausente\n");
    exit(1);
}
require_once $client;
$certDir = $argv[1] ?? '';
$failed = 0;
foreach ([
    ['below', 'valid', 'ca', 1048575],
    ['exact', 'valid', 'ca', 1048576],
    ['oversize', 'valid', 'ca', 'RESPONSE_TOO_LARGE', 'STOPPED'],
    ['error-large', 'valid', 'ca', 'RESPONSE_TOO_LARGE', 'STOPPED'],
    ['error-client-large', 'valid', 'ca', 'RESPONSE_TOO_LARGE', 'STOPPED'],
    ['compressed', 'valid', 'ca', 'RESPONSE_TOO_LARGE'],
    ['below', 'valid', 'other-ca', 'TRANSPORT_FAILURE'],
    ['below', 'wrong-host', 'ca', 'TRANSPORT_FAILURE'],
    ['below', 'expired', 'ca', 'TRANSPORT_FAILURE'],
    ['redirect-local', 'valid', 'ca', 'REDIRECT_BLOCKED', 'NO_REDIRECT'],
    ['redirect-other', 'valid', 'ca', 'REDIRECT_BLOCKED', 'NO_REDIRECT'],
    ['delay', 'valid', 'ca', 'BUDGET_TIME_EXHAUSTED'],
] as $index => $case) {
    [$mode, $certificate, $ca, $expected, $serverExpected] = array_pad($case, 5, null);
    $process = proc_open(
        [PHP_BINARY, __FILE__, 'server', "$certDir/$certificate.crt", "$certDir/$certificate.key", $mode],
        [0 => ['file', '/dev/null', 'r'], 1 => ['pipe', 'w'], 2 => ['file', '/dev/null', 'w']],
        $pipes,
    );
    $port = (int) fgets($pipes[1]);
    try {
        $result = (new HomologationLoopbackHttps($port, "$certDir/$ca.crt"))->receive($mode === 'delay' ? 100 : 5000, 'synthetic-local-header-only');
        $observed = $result['bytes'];
    } catch (RuntimeException $failure) {
        $observed = $failure->getMessage();
    }
    $serverOutcome = trim(stream_get_contents($pipes[1]));
    fclose($pipes[1]);
    $exit = proc_close($process);
    $pass = $exit === 0 && $observed === $expected && ($serverExpected === null || $serverExpected === $serverOutcome);
    $failed += (int) ! $pass;
    echo ($pass ? 'PASS' : 'FAIL').' TLS '.($index + 1)." $mode / $certificate / $ca\n";
}
exit($failed === 0 ? 0 : 1);
