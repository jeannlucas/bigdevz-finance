<?php

namespace App\Services\Push;

use App\Models\PushSubscription;
use GuzzleHttp\Client;
use Minishlink\WebPush\Subscription;
use Minishlink\WebPush\WebPush;
use Psr\Http\Client\ClientInterface;

/** Entrega cifrada aos serviços de notificação dos navegadores. */
class PushTransport
{
    public function __construct(
        private readonly PushKeys $keys,
        private readonly ?ClientInterface $client = null,
    ) {}

    /**
     * @param  iterable<PushSubscription>  $subscriptions
     * @return array{sent: int, expired: list<int>, failed: list<int|null>}
     */
    public function send(iterable $subscriptions, string $payload): array
    {
        $push = new WebPush(['VAPID' => $this->keys->vapid()], ['TTL' => 12 * 3600], $this->client ?? new Client([
            'timeout' => 10,
            'connect_timeout' => 5,
            'allow_redirects' => false,
        ]));
        $result = ['sent' => 0, 'expired' => [], 'failed' => []];

        foreach ($subscriptions as $subscription) {
            $report = $push->sendOneNotification(Subscription::create([
                'endpoint' => $subscription->endpoint,
                'keys' => ['p256dh' => $subscription->p256dh, 'auth' => $subscription->auth],
                'contentEncoding' => 'aes128gcm',
            ]), $payload);

            if ($report->isSuccess()) {
                $result['sent']++;
            } elseif ($report->isSubscriptionExpired()) {
                $result['expired'][] = $subscription->id;
            } else {
                $result['failed'][] = $report->getResponse()?->getStatusCode();
            }
        }

        return $result;
    }
}
