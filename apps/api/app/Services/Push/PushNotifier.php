<?php

namespace App\Services\Push;

use App\Models\PushSubscription;
use App\Models\User;
use Illuminate\Support\Facades\Log;
use Throwable;

/** Envia um aviso a todos os aparelhos ativados da pessoa. */
class PushNotifier
{
    public function __construct(private readonly PushTransport $transport) {}

    /**
     * Texto sem valores nem nomes: aparece na tela bloqueada.
     *
     * @param  'due'|'bank'|'connection'|'test'  $kind
     * @return int aparelhos que receberam
     */
    public function send(User $user, string $kind, string $title, string $body, ?int $spaceId = null): int
    {
        $sent = 0;
        foreach (PushSubscription::where('user_id', $user->id)->get() as $subscription) {
            try {
                $result = $this->transport->send([$subscription], json_encode([
                    'title' => $title,
                    'body' => $body,
                    'kind' => $kind,
                    'space_id' => $spaceId,
                ], JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE));
            } catch (Throwable $error) {
                // Um aparelho com problema não impede os demais.
                Log::warning('push: falha no envio', ['kind' => $kind, 'error' => $error::class]);

                continue;
            }

            $sent += $result['sent'];
            if ($result['expired'] !== []) {
                $subscription->delete();
            }
            if ($result['failed'] !== []) {
                Log::warning('push: entrega recusada', ['kind' => $kind, 'status' => $result['failed']]);
            }
        }

        return $sent;
    }
}
