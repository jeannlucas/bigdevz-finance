<?php

declare(strict_types=1);

/**
 * CP-01.0 — Comparador Determinístico de Baseline Financeiro
 * Retorna exit code 0 se idênticos, != 0 se houver qualquer divergência.
 */

if ($argc < 3) {
    fwrite(STDERR, "Uso: php compare_baseline.php <expected.json> <observed.json>\n");
    exit(2);
}

$expected = json_decode((string) file_get_contents($argv[1]), true, 512, JSON_THROW_ON_ERROR)['baseline'];
$observed = json_decode((string) file_get_contents($argv[2]), true, 512, JSON_THROW_ON_ERROR)['baseline'];

$diffs = [];

$compare = function (mixed $exp, mixed $obs, string $path) use (&$compare, &$diffs): void {
    if (is_array($exp) && is_array($obs)) {
        $keys = array_unique(array_merge(array_keys($exp), array_keys($obs)));
        foreach ($keys as $key) {
            if (!array_key_exists($key, $exp)) {
                $diffs[] = ['path' => "{$path}.{$key}", 'expected' => 'MISSING', 'observed' => $obs[$key], 'severity' => 'P0'];
                continue;
            }
            if (!array_key_exists($key, $obs)) {
                $diffs[] = ['path' => "{$path}.{$key}", 'expected' => $exp[$key], 'observed' => 'MISSING', 'severity' => 'P0'];
                continue;
            }
            $compare($exp[$key], $obs[$key], "{$path}.{$key}");
        }
        return;
    }

    if ($exp !== $obs) {
        $diffs[] = ['path' => $path, 'expected' => $exp, 'observed' => $obs, 'severity' => 'P0'];
    }
};

$compare($expected, $observed, 'baseline');

if ($diffs === []) {
    echo "PASS: Baseline idêntico (SHA-256: {$observed['canonical_sha256']}).\n";
    exit(0);
}

echo "FAIL: Divergências detectadas no baseline:\n";
foreach ($diffs as $diff) {
    echo sprintf(
        "  [%s] %s | esperado=%s | observado=%s\n",
        $diff['severity'],
        $diff['path'],
        json_encode($diff['expected']),
        json_encode($diff['observed'])
    );
}
exit(1);
