<?php

return [
    // Contato exigido pelos serviços de notificação: o endereço do sistema.
    'subject' => env('PUSH_SUBJECT', env('APP_URL', 'https://finance.bigdevz.com')),

    // Só os serviços oficiais dos navegadores: o endereço vem do aparelho e
    // não pode levar o servidor a chamar outro destino.
    'allowed_hosts' => [
        'fcm.googleapis.com',
        'push.services.mozilla.com',
        'push.apple.com',
        'notify.windows.com',
    ],

    'connection_warning_days' => 7,
];
