<?php

declare(strict_types=1);

namespace BigDevZ\Homologation\Pluggy;

use RuntimeException;
use Throwable;

function hrtime(bool $numeric): int
{
    return $GLOBALS['hom02Clock'] * 1_000_000;
}

foreach (['HomologationTransportInterface', 'HomologationBudgetAndPolicy', 'HomologationCredentialVault', 'GuardedCurlHomologationTransport', 'HomologationRunner'] as $class) {
    require_once __DIR__.'/../harness/'.$class.'.php';
}

const ITEM = '00000000-0000-4000-8000-000000000020';
const ACCOUNT = '00000000-0000-4000-8000-000000000021';
const OTHER = '00000000-0000-4000-8000-000000000022';
const MARKER = 'testing-marker-573a';

function fixtures(): array
{
    return [
        [200, '{"apiKey":"synthetic-api-token"}'],
        [200, json_encode(['id' => ITEM, 'status' => 'UPDATED', 'executionStatus' => 'SUCCESS', 'connector' => ['id' => 200], 'consentExpiresAt' => '2099-01-01T00:00:00Z', 'error' => null])],
        [200, json_encode(['results' => [['id' => OTHER, 'itemId' => ITEM], ['id' => ACCOUNT, 'itemId' => ITEM]]])],
        [200, '{"results":[{"id":"'.OTHER.'","accountId":"'.ACCOUNT.'","currencyCode":"BRL","date":"2024-02-29T00:00:00Z","status":"POSTED","amount":1.23e2}],"next":null}'],
    ];
}

function simulate(array $responses, ?string $account = ACCOUNT, int $start = 1000): array
{
    $GLOBALS['hom02Clock'] = 1000;
    $transport = new class($responses) implements HomologationTransportInterface
    {
        public array $calls = [];

        public function __construct(private array $responses) {}

        public function send(string $method, string $url, array $headers = [], ?string $body = null, int $timeoutMs = 5000): array
        {
            $this->calls[] = [$method, $url, $timeoutMs];
            $response = array_shift($this->responses);
            if ($response instanceof Throwable) {
                throw $response;
            }
            [$status, $content, $headers, $advance] = array_pad($response ?? [500, '{}'], 4, null);
            $GLOBALS['hom02Clock'] += $advance ?? 0;

            return ['status' => $status, 'headers' => $headers ?? [], 'body' => $content];
        }
    };
    $vault = new HomologationCredentialVault('synthetic-id', 'synthetic-secret', ITEM, $account);
    $runner = new HomologationRunner($transport, $vault, new HomologationBudgetAndPolicy(15000, $start));
    try {
        $result = $runner->run();
        $code = $result['status'];
    } catch (Throwable $failure) {
        $code = str_contains($failure->getMessage(), MARKER) ? 'RAW_ERROR_EXPOSED' : explode(':', $failure->getMessage(), 2)[0];
        $result = null;
    }

    return [$code, count($transport->calls), $transport->calls, $result, $vault];
}

function check(bool $condition): void
{
    if (! $condition) {
        throw new RuntimeException('ASSERTION_FAILED');
    }
}

function expected(array $responses, string $code, int $calls, ?string $account = ACCOUNT): void
{
    $result = simulate($responses, $account);
    check($result[0] === $code && $result[1] === $calls);
}

$cases = [
    'F01 entrega final no prazo estrito' => function () {
        foreach ([14999 => 'SIMULATED_OK', 15000 => 'BUDGET_TIME_EXHAUSTED', 15001 => 'BUDGET_TIME_EXHAUSTED'] as $elapsed => $code) {
            $f = fixtures();
            $f[3][2] = [];
            $f[3][3] = $elapsed;
            $result = simulate($f);
            check($result[0] === $code && $result[1] === 4);
        }
    },
    'F01 primeiro despacho e orçamento restante' => function () {
        $result = simulate(fixtures(), ACCOUNT, -14000);
        check($result[0] === 'BUDGET_TIME_EXHAUSTED' && $result[1] === 0);
        $result = simulate(fixtures(), ACCOUNT, -13999);
        check($result[2][0][2] === 1);
    },
    'F01 prazo impede avanço da página' => function () {
        $f = fixtures();
        $f[3][1] = '{"results":[],"next":"?accountId='.ACCOUNT.'&after=cursor"}';
        $f[3][2] = [];
        $f[3][3] = 15000;
        expected($f, 'BUDGET_TIME_EXHAUSTED', 4);
    },
    'F02 teto em qualquer status' => function () {
        foreach ([200, 429, 503] as $status) {
            expected([[$status, str_repeat('x', 1048577)]], 'RESPONSE_TOO_LARGE', 1);
        }
    },
    'F03 Item divergente, conector, estados e expiração' => function () {
        $f = fixtures();
        $item = json_decode($f[1][1], true);
        foreach ([
            ['id' => OTHER], ['connector' => ['id' => 999]], ['status' => 'CONSENT_REVOKED'],
            ['status' => 'UNKNOWN'], ['consentExpiresAt' => '2000-01-01T00:00:00Z'],
            ['consentExpiresAt' => null], ['error' => ['code' => 'USER_AUTHORIZATION_EXPIRED']],
            ['executionStatus' => 'PARTIAL_SUCCESS'], ['hasResourcesPendingAuthorization' => true],
        ] as $delta) {
            $f[1][1] = json_encode(array_replace($item, $delta));
            expected($f, 'ITEM_NOT_AUTHORIZED', 2);
        }
        $f[1][1] = '[]';
        expected($f, 'INVALID_RESPONSE', 2);
    },
    'F03 seleção explícita e vínculo de conta' => function () {
        $result = simulate(fixtures());
        check($result[0] === 'SIMULATED_OK' && str_contains($result[2][3][1], ACCOUNT));
        expected(fixtures(), 'ACCOUNT_SELECTION_REQUIRED', 0, null);
        expected(fixtures(), 'ACCOUNT_NOT_AUTHORIZED', 3, ITEM);
        $f = fixtures();
        $f[2][1] = json_encode(['results' => [['id' => ACCOUNT, 'itemId' => OTHER]]]);
        expected($f, 'ACCOUNT_NOT_AUTHORIZED', 3);
    },
    'F03 cursor opaco com escopo fixo' => function () {
        $f = fixtures();
        $next = '?accountId='.ACCOUNT.'&after=opaque%2B%3D';
        $f[3][1] = json_encode(['results' => [], 'next' => $next]);
        $f[] = [200, '{"results":[],"next":null}'];
        $result = simulate($f);
        check($result[0] === 'SIMULATED_OK' && $result[1] === 5 && str_ends_with($result[2][4][1], $next));
        foreach ([1, '?accountId='.OTHER.'&after=opaque', 'https://example.invalid/v2/transactions', '/accounts?after=a', $next.'&dateFrom=2024-01-01', $next.'&accountId='.ACCOUNT, '?accountId='.ACCOUNT.'&after='] as $invalid) {
            $f[3][1] = json_encode(['results' => [], 'next' => $invalid]);
            expected($f, 'INVALID_CURSOR', 4);
        }
        $f[3][1] = $f[4][1] = json_encode(['results' => [], 'next' => $next]);
        expected($f, 'INVALID_CURSOR', 5);
        $f[4][1] = json_encode(['results' => [], 'next' => '?accountId='.ACCOUNT.'&after=other']);
        $result = simulate($f);
        check($result[0] === 'SIMULATED_OK' && $result[1] === 5 && $result[3]['sample_limited'] === true);
    },
    'F04 mensagens arbitrárias contidas e descarte lógico' => function () {
        $vault = new HomologationCredentialVault('synthetic-id', 'synthetic-secret', ITEM, ACCOUNT);
        foreach (['{"nested":{"apiKey":"'.MARKER.'"}}', 'Authorization: Bearer '.MARKER, 'X-API-KEY: '.MARKER] as $message) {
            check(! str_contains($vault->sanitizeText($message), MARKER));
        }
        $result = simulate([new RuntimeException(MARKER)]);
        check($result[0] === 'TRANSPORT_FAILURE' && $result[4]->clientSecret() === '');
    },
    'F05 executável local e falha sem TTY' => function () {
        $path = __DIR__.'/../harness/prepare.php';
        check(is_file($path));
        $process = proc_open([PHP_BINARY, $path], [0 => ['pipe', 'r'], 1 => ['pipe', 'w'], 2 => ['pipe', 'w']], $pipes);
        fwrite($pipes[0], MARKER."\n");
        fclose($pipes[0]);
        $output = stream_get_contents($pipes[1]).stream_get_contents($pipes[2]);
        fclose($pipes[1]);
        fclose($pipes[2]);
        check(proc_close($process) !== 0 && str_contains($output, 'TTY_REQUIRED') && ! str_contains($output, MARKER));
    },
    'F06 tipos, precisão e campos semânticos' => function () {
        $f = fixtures();
        foreach (['999999999999.99', '1.2300e+2', '-0.01'] as $amount) {
            $case = $f;
            $case[3][1] = str_replace('1.23e2', $amount, $f[3][1]);
            expected($case, 'SIMULATED_OK', 4);
        }
        foreach (['1000000000000.00', '1e999', '1.234567890123456789', 'true', 'null', '"123.45"', '{}'] as $amount) {
            $case = $f;
            $case[3][1] = str_replace('1.23e2', $amount, $f[3][1]);
            expected($case, 'INVALID_TRANSACTION', 4);
        }
        foreach ([
            ['"BRL"', '"USD"'], ['"currencyCode":"BRL",', ''], ['"amount":1.23e2', '"other":null'],
            ['"POSTED"', '"UNKNOWN"'], ['"status":"POSTED",', ''], ['2024-02-29', '2023-02-29'],
            ['00:00:00Z', '00:00:00+00:99'], ['"accountId":"'.ACCOUNT.'"', '"accountId":"'.OTHER.'"'],
        ] as [$from, $to]) {
            $case = $f;
            $case[3][1] = str_replace($from, $to, $f[3][1]);
            expected($case, 'INVALID_TRANSACTION', 4);
        }
        foreach (['{"results":{},"next":null}', '{"results":[]}', '{"results":[],"results":[],"next":null}'] as $body) {
            $case = $f;
            $case[3][1] = $body;
            expected($case, 'INVALID_RESPONSE', 4);
        }
    },
    'F07 zero retries e sinal seguro de espera' => function () {
        foreach ([null, '60', 'invalid', 'Wed, 21 Oct 2037 07:28:00 GMT'] as $value) {
            foreach ([429, 503] as $status) {
                $headers = $value === null ? [] : ['Retry-After' => $value];
                $suffix = in_array($value, ['60', 'Wed, 21 Oct 2037 07:28:00 GMT'], true) ? '_RETRY_AFTER_PRESENT' : '';
                expected([[$status, '{}', $headers]], 'HTTP_ERROR_'.$status.$suffix, 1);
            }
        }
        check(! method_exists(HomologationBudgetAndPolicy::class, 'sanitizeRetryAfterMs'));
    },
    'F08 allowlist exata e bloqueio incondicional' => function () {
        foreach (['/auth-extra', '/accounts/extra', '/items/', '/v2/transactions/extra'] as $path) {
            try {
                GuardedCurlHomologationTransport::assertAllowedUrl('https://api.pluggy.ai'.$path);
            } catch (RuntimeException) {
                continue;
            }
            throw new RuntimeException('UNEXPECTED_ROUTE');
        }
        try {
            (new GuardedCurlHomologationTransport(false, 'synthetic', 'INDIVIDUAL_HOMOLOGATION_AUTHORIZED'))->send('POST', 'https://api.pluggy.ai/auth');
        } catch (RuntimeException $failure) {
            check(str_starts_with($failure->getMessage(), 'BLOCKED_SAFE_DEFAULT'));

            return;
        }
        throw new RuntimeException('EGRESS_NOT_BLOCKED');
    },
];

$failures = 0;
foreach ($cases as $label => $test) {
    try {
        $test();
        echo "PASS $label\n";
    } catch (Throwable) {
        $failures++;
        echo "FAIL $label\n";
    }
}
echo count($cases)." casos, $failures falhas\n";
exit($failures === 0 ? 0 : 1);
