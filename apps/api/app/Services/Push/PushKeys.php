<?php

namespace App\Services\Push;

use Illuminate\Support\Facades\Crypt;
use Illuminate\Support\Facades\DB;
use Minishlink\WebPush\VAPID;

/**
 * Chaves que identificam este servidor nos serviços de notificação. São
 * criadas no primeiro uso; trocá-las invalida os aparelhos já ativados.
 */
class PushKeys
{
    public function publicKey(): string
    {
        return $this->row()->public_key;
    }

    /** @return array{subject: string, publicKey: string, privateKey: string} */
    public function vapid(): array
    {
        $row = $this->row();

        return [
            'subject' => (string) config('push.subject'),
            'publicKey' => $row->public_key,
            'privateKey' => Crypt::decryptString($row->private_key),
        ];
    }

    private function row(): object
    {
        $row = DB::table('push_keys')->find(1);
        if ($row !== null) {
            return $row;
        }

        $keys = VAPID::createVapidKeys();
        // Duas requisições simultâneas: vale a primeira que gravar.
        DB::table('push_keys')->insertOrIgnore([
            'id' => 1,
            'public_key' => $keys['publicKey'],
            'private_key' => Crypt::encryptString($keys['privateKey']),
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        return DB::table('push_keys')->find(1);
    }
}
