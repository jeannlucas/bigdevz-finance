<?php

declare(strict_types=1);

require_once __DIR__.'/../harness/HomologationTransportInterface.php';
require_once __DIR__.'/../harness/GuardedCurlHomologationTransport.php';
require_once __DIR__.'/../harness/HomologationBudgetAndPolicy.php';
require_once __DIR__.'/../harness/HomologationCredentialVault.php';
require_once __DIR__.'/../harness/HomologationRunner.php';

use BigDevZ\Homologation\Pluggy\GuardedCurlHomologationTransport;
use BigDevZ\Homologation\Pluggy\HomologationBudgetAndPolicy;
use BigDevZ\Homologation\Pluggy\HomologationCredentialVault;
use BigDevZ\Homologation\Pluggy\HomologationRunner;
use BigDevZ\Homologation\Pluggy\HomologationTransportInterface;

$passed = 0;
$failed = 0;

function assertTrue(bool $condition, string $label): void
{
    global $passed, $failed;
    if ($condition) {
        $passed++;
        echo "PASS: {$label}\n";
    } else {
        $failed++;
        echo "FAIL: {$label}\n";
    }
}

function assertThrows(callable $fn, string $expectedSubstring, string $label): void
{
    global $passed, $failed;
    try {
        $fn();
        $failed++;
        echo "FAIL: {$label} (não lançou exceção)\n";
    } catch (Throwable $e) {
        if (str_contains($e->getMessage(), $expectedSubstring)) {
            $passed++;
            echo "PASS: {$label}\n";
        } else {
            $failed++;
            echo "FAIL: {$label} (mensagem inesperada: {$e->getMessage()})\n";
        }
    }
}

// 1. Bloqueio de execução real
$lockedTransport = new GuardedCurlHomologationTransport(true, 'auth-token', 'INDIVIDUAL_HOMOLOGATION_AUTHORIZED');
assertThrows(
    fn () => $lockedTransport->send('POST', 'https://api.pluggy.ai/auth'),
    'BLOCKED_EXTERNAL_EGRESS',
    'bloqueio de execução real ativo por padrão'
);

// 2. Rejeição de configuração incompleta / ambiente não autorizado
$unauthEnvTransport = new GuardedCurlHomologationTransport(false, 'auth-token', 'CP-01.HOM.0-PREPARATION');
assertThrows(
    fn () => $unauthEnvTransport->send('POST', 'https://api.pluggy.ai/auth'),
    'BLOCKED_ENVIRONMENT',
    'rejeição de ambiente não autorizado'
);

// 3. Proteção de credenciais sintéticas e sanitização
assertThrows(
    fn () => new HomologationCredentialVault('', 'secret-synth', 'item-synth'),
    'CREDENTIALS_INCOMPLETE',
    'rejeição de credenciais incompletas'
);
function syntheticVault(): HomologationCredentialVault
{
    return new HomologationCredentialVault(
        'cid-synth-1234', 'csec-synth-5678',
        '00000000-0000-4000-8000-000000000020', '00000000-0000-4000-8000-000000000021',
    );
}

$vault = syntheticVault();
$sanitized = $vault->sanitizeText('Erro com cid-synth-1234 e csec-synth-5678 e apiKey=jwt-secret-token');
assertTrue(
    ! str_contains($sanitized, 'cid-synth-1234')
    && ! str_contains($sanitized, 'csec-synth-5678')
    && ! str_contains($sanitized, 'jwt-secret-token'),
    'sanitização de credenciais e tokens em erros'
);

// 4. Allowlist de destinos
assertThrows(
    fn () => GuardedCurlHomologationTransport::assertAllowedUrl('http://api.pluggy.ai/auth'),
    'TLS_REQUIRED',
    'rejeição de HTTP sem TLS'
);
assertThrows(
    fn () => GuardedCurlHomologationTransport::assertAllowedUrl('https://evil.example.com/auth'),
    'HOST_NOT_ALLOWED',
    'rejeição de host fora da allowlist'
);

// 5. Orçamento de chamadas, páginas, timeouts e Retry-After
$policy = new HomologationBudgetAndPolicy(1000, 1000);
assertThrows(
    fn () => $policy->consumeRequestSlot(2000),
    'BUDGET_TIME_EXHAUSTED',
    'orçamento temporal monotônico esgotado no limite'
);
$policyReq = new HomologationBudgetAndPolicy(15000, 1000);
for ($i = 0; $i < 10; $i++) {
    $policyReq->consumeRequestSlot(1000 + $i);
}
assertThrows(
    fn () => $policyReq->consumeRequestSlot(1020),
    'BUDGET_REQUESTS_EXHAUSTED',
    'limite de 10 requisições imposto'
);
assertTrue(HomologationBudgetAndPolicy::MAX_RETRIES === 0, 'sem retry em erro de autenticação 401');
assertTrue(! method_exists($policyReq, 'sanitizeRetryAfterMs'), 'sem helper que encurta Retry-After');

// 6. Fluxo completo simulado (2 páginas, sem persistência, precisão monetária)
$mockTransport = new class implements HomologationTransportInterface
{
    public function send(string $method, string $url, array $headers = [], ?string $body = null, int $timeoutMs = 5000): array
    {
        if (str_ends_with($url, '/auth')) {
            return ['status' => 200, 'headers' => [], 'body' => '{"apiKey":"synth-key"}'];
        }
        if (str_contains($url, '/items/')) {
            return ['status' => 200, 'headers' => [], 'body' => '{"id":"00000000-0000-4000-8000-000000000020","status":"UPDATED","executionStatus":"SUCCESS","connector":{"id":200},"error":null,"consentExpiresAt":"2099-01-01T00:00:00Z"}'];
        }
        if (str_contains($url, '/accounts')) {
            return ['status' => 200, 'headers' => [], 'body' => '{"results":[{"id":"00000000-0000-4000-8000-000000000021","itemId":"00000000-0000-4000-8000-000000000020","balance":1500.00}]}'];
        }
        if (str_contains($url, 'after=cursor2')) {
            return ['status' => 200, 'headers' => [], 'body' => '{"results":[{"id":"00000000-0000-4000-8000-000000000023","accountId":"00000000-0000-4000-8000-000000000021","amount":-25.50,"currencyCode":"BRL","date":"2024-01-02T00:00:00Z","status":"POSTED"}],"next":null}'];
        }

        return ['status' => 200, 'headers' => [], 'body' => '{"results":[{"id":"00000000-0000-4000-8000-000000000022","accountId":"00000000-0000-4000-8000-000000000021","amount":100.00,"currencyCode":"BRL","date":"2024-01-01T00:00:00Z","status":"POSTED"}],"next":"?accountId=00000000-0000-4000-8000-000000000021&after=cursor2"}'];
    }
};

$runner = new HomologationRunner($mockTransport, $vault, new HomologationBudgetAndPolicy);
$result = $runner->run();
assertTrue($result['status'] === 'SIMULATED_OK', 'fluxo simulado completo aprovado');
assertTrue($result['requests_made'] === 5, 'contagem exata de 5 requisições');
assertTrue($result['pages_fetched'] === 2, 'limite de 2 páginas respeitado');
assertTrue($result['persisted_records'] === 0, 'ausência de persistência financeira comprovada');

// 7. Rejeição de redirect e consentimento revogado
$redirectTransport = new class implements HomologationTransportInterface
{
    public function send(string $method, string $url, array $headers = [], ?string $body = null, int $timeoutMs = 5000): array
    {
        return ['status' => 302, 'headers' => ['Location' => 'https://evil.example.com'], 'body' => ''];
    }
};
$redirectRunner = new HomologationRunner($redirectTransport, syntheticVault(), new HomologationBudgetAndPolicy);
assertThrows(
    fn () => $redirectRunner->run(),
    'REDIRECT_BLOCKED',
    'rejeição de redirect não autorizado'
);

$vault->wipe();
assertTrue($vault->clientId() === '', 'limpeza de credenciais em memória');

echo "\nTotal: {$passed} passed, {$failed} failed.\n";
exit($failed > 0 ? 1 : 0);
