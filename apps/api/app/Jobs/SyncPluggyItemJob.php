<?php

namespace App\Jobs;

use App\Models\PluggyItem;
use App\Services\Pluggy\PluggySyncService;
use Illuminate\Bus\Queueable;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Foundation\Bus\Dispatchable;
use Illuminate\Queue\InteractsWithQueue;
use Illuminate\Queue\SerializesModels;

class SyncPluggyItemJob implements ShouldQueue
{
    use Dispatchable, InteractsWithQueue, Queueable, SerializesModels;

    public int $tries = 2;

    public int $timeout = 180;

    public function __construct(
        public readonly int $pluggyItemId,
        public readonly string $trigger = 'scheduled',
    ) {}

    public function handle(PluggySyncService $syncService): void
    {
        $item = PluggyItem::find($this->pluggyItemId);
        if ($item === null || $item->isRevoked()) {
            return;
        }

        $syncService->syncItem($item, $this->trigger);
    }
}
