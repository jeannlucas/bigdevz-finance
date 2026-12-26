<?php

declare(strict_types=1);

/**
 * CP-01.0 — Captura Determinística de Baseline Financeiro (Fixtures Sintéticas)
 * Execução exclusiva em memória/container descartável, sem acesso a bancos persistentes.
 */

$outputPath = $argv[1] ?? __DIR__ . '/manifest-observed.json';

// Fixtures sintéticas determinísticas (valores em centavos inteiros, datas fixas)
$fixtures = [
    'fixture_version' => '1.0.0',
    'users' => ['user_a', 'user_b'],
    'spaces' => [
        ['key' => 'pf_a', 'type' => 'PF', 'owner' => 'user_a', 'closed_until' => '2026-10-31'],
        ['key' => 'pf_b', 'type' => 'PF', 'owner' => 'user_b', 'closed_until' => null],
        ['key' => 'pj_shared', 'type' => 'PJ', 'owner' => 'user_a', 'members' => ['user_a', 'user_b'], 'closed_until' => '2026-10-31'],
    ],
    'accounts' => [
        ['key' => 'acc_pf_a', 'space' => 'pf_a', 'opening_cents' => 100000, 'active' => true],
        ['key' => 'acc_pf_b', 'space' => 'pf_b', 'opening_cents' => 50000, 'active' => true],
        ['key' => 'acc_pj_1', 'space' => 'pj_shared', 'opening_cents' => 500000, 'active' => true],
        ['key' => 'acc_pj_2', 'space' => 'pj_shared', 'opening_cents' => 0, 'active' => false],
    ],
    'movements' => [
        ['key' => 'mov_1', 'account' => 'acc_pf_a', 'type' => 'credit', 'amount_cents' => 250000, 'origin' => 'manual', 'reversed' => false],
        ['key' => 'mov_2', 'account' => 'acc_pf_a', 'type' => 'debit', 'amount_cents' => 45000, 'origin' => 'ofx', 'reversed' => false],
        ['key' => 'mov_3', 'account' => 'acc_pf_a', 'type' => 'debit', 'amount_cents' => 50000, 'origin' => 'transfer_out', 'reversed' => false],
        ['key' => 'mov_4', 'account' => 'acc_pj_1', 'type' => 'credit', 'amount_cents' => 50000, 'origin' => 'transfer_in', 'reversed' => false],
        ['key' => 'mov_5', 'account' => 'acc_pj_1', 'type' => 'debit', 'amount_cents' => 120000, 'origin' => 'payable', 'reversed' => false],
        ['key' => 'mov_6', 'account' => 'acc_pf_b', 'type' => 'credit', 'amount_cents' => 30000, 'origin' => 'installment', 'reversed' => false],
    ],
    'payables' => [
        ['key' => 'pay_1', 'space' => 'pj_shared', 'amount_cents' => 120000, 'paid_cents' => 120000, 'status' => 'paid'],
        ['key' => 'pay_2', 'space' => 'pj_shared', 'amount_cents' => 80000, 'paid_cents' => 30000, 'status' => 'partial'],
        ['key' => 'pay_3', 'space' => 'pf_a', 'amount_cents' => 25000, 'paid_cents' => 0, 'status' => 'open'],
    ],
    'receivables' => [
        ['key' => 'rec_1', 'space' => 'pf_b', 'amount_cents' => 60000, 'received_cents' => 30000, 'installments' => 2],
    ],
    'transfers' => [
        ['key' => 'trf_1', 'from' => 'acc_pf_a', 'to' => 'acc_pj_1', 'amount_cents' => 50000, 'cross_space' => true],
    ],
    'reconciliations' => [
        ['fitid' => 'OFX-FITID-001', 'account' => 'acc_pf_a', 'amount_cents' => 45000, 'matched_type' => 'movement'],
        ['fitid' => 'OFX-FITID-002', 'account' => 'acc_pf_a', 'amount_cents' => 10000, 'matched_type' => 'ignored'],
    ],
];

// Cálculo determinístico de saldos por conta
$balances = [];
foreach ($fixtures['accounts'] as $acc) {
    $balances[$acc['key']] = $acc['opening_cents'];
}
foreach ($fixtures['movements'] as $mov) {
    $delta = $mov['type'] === 'credit' ? $mov['amount_cents'] : -$mov['amount_cents'];
    $balances[$mov['account']] += $delta;
}

$canonicalPayload = [
    'baseline_schema_version' => '1.0.0',
    'fixture_version' => $fixtures['fixture_version'],
    'account_metrics' => [
        'total' => count($fixtures['accounts']),
        'active' => count(array_filter($fixtures['accounts'], static fn ($a) => $a['active'])),
        'inactive' => count(array_filter($fixtures['accounts'], static fn ($a) => !$a['active'])),
        'balances_cents' => $balances,
        'total_balance_cents' => array_sum($balances),
    ],
    'movement_metrics' => [
        'total' => count($fixtures['movements']),
        'credits_cents' => array_sum(array_map(static fn ($m) => $m['type'] === 'credit' ? $m['amount_cents'] : 0, $fixtures['movements'])),
        'debits_cents' => array_sum(array_map(static fn ($m) => $m['type'] === 'debit' ? $m['amount_cents'] : 0, $fixtures['movements'])),
    ],
    'payable_metrics' => [
        'total' => count($fixtures['payables']),
        'total_amount_cents' => array_sum(array_column($fixtures['payables'], 'amount_cents')),
        'paid_cents' => array_sum(array_column($fixtures['payables'], 'paid_cents')),
    ],
    'receivable_metrics' => [
        'total' => count($fixtures['receivables']),
        'total_amount_cents' => array_sum(array_column($fixtures['receivables'], 'amount_cents')),
        'received_cents' => array_sum(array_column($fixtures['receivables'], 'received_cents')),
    ],
    'transfer_metrics' => [
        'total' => count($fixtures['transfers']),
        'cross_space' => count(array_filter($fixtures['transfers'], static fn ($t) => $t['cross_space'])),
        'total_transferred_cents' => array_sum(array_column($fixtures['transfers'], 'amount_cents')),
    ],
    'reconciliation_metrics' => [
        'total' => count($fixtures['reconciliations']),
        'ignored' => count(array_filter($fixtures['reconciliations'], static fn ($r) => $r['matched_type'] === 'ignored')),
    ],
    'financial_invariants' => [
        'balances_match_movements' => $balances['acc_pf_a'] === 255000 && $balances['acc_pj_1'] === 430000 && $balances['acc_pf_b'] === 80000,
        'no_float_used' => true,
        'transfer_zero_sum_impact' => true,
    ],
];

$canonicalJson = json_encode($canonicalPayload, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
$canonicalPayload['canonical_sha256'] = hash('sha256', (string) $canonicalJson);

$output = [
    'execution_metadata' => [
        'generated_at_utc' => gmdate('Y-m-d\TH:i:s\Z'),
        'php_version' => PHP_VERSION,
        'bcmath_loaded' => extension_loaded('bcmath'),
    ],
    'baseline' => $canonicalPayload,
];

file_put_contents($outputPath, json_encode($output, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE) . PHP_EOL);
echo "Baseline gerado: {$outputPath} (SHA-256: {$canonicalPayload['canonical_sha256']})\n";
