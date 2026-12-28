<?php

declare(strict_types=1);

namespace BigDevZ\Homologation\Pluggy;

use RuntimeException;

final class HomologationBudgetAndPolicy
{
    public const MAX_TOTAL_REQUESTS = 10;

    public const MAX_TRANSACTION_PAGES = 2;

    public const MAX_RETRIES = 0;

    public const MAX_RESPONSE_BYTES = 1048576;

    public const DEFAULT_CONNECT_TIMEOUT_MS = 3000;

    public const DEFAULT_REQUEST_TIMEOUT_MS = 5000;

    public const DEFAULT_TOTAL_BUDGET_MS = 15000;

    private int $requestsMade = 0;

    private int $pagesFetched = 0;

    private readonly int $deadlineMs;

    public function __construct(int $totalBudgetMs = self::DEFAULT_TOTAL_BUDGET_MS, ?int $startMonotonicMs = null)
    {
        if ($totalBudgetMs <= 0 || $totalBudgetMs > self::DEFAULT_TOTAL_BUDGET_MS) {
            throw new RuntimeException('INVALID_BUDGET');
        }

        $this->deadlineMs = ($startMonotonicMs ?? self::nowMs()) + $totalBudgetMs;
    }

    public static function nowMs(): int
    {
        return intdiv(hrtime(true), 1_000_000);
    }

    public function remainingMs(?int $nowMonotonicMs = null): int
    {
        $remaining = $this->deadlineMs - ($nowMonotonicMs ?? self::nowMs());
        if ($remaining <= 0) {
            throw new RuntimeException('BUDGET_TIME_EXHAUSTED');
        }

        return $remaining;
    }

    public function consumeRequestSlot(?int $nowMonotonicMs = null): int
    {
        $remaining = $this->remainingMs($nowMonotonicMs);
        if ($this->requestsMade >= self::MAX_TOTAL_REQUESTS) {
            throw new RuntimeException('BUDGET_REQUESTS_EXHAUSTED');
        }
        $this->requestsMade++;

        return min(self::DEFAULT_REQUEST_TIMEOUT_MS, $remaining);
    }

    public function consumeTransactionPageSlot(): void
    {
        $this->remainingMs();
        if ($this->pagesFetched >= self::MAX_TRANSACTION_PAGES) {
            throw new RuntimeException('BUDGET_PAGES_EXHAUSTED');
        }
        $this->pagesFetched++;
    }

    public function requestsMade(): int
    {
        return $this->requestsMade;
    }

    public function pagesFetched(): int
    {
        return $this->pagesFetched;
    }
}
