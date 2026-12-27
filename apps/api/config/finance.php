<?php

return [
    // Fuso usado para datas de calendário ("hoje", vencidas). Instantes de
    // auditoria continuam em UTC (timestamptz).
    'timezone' => env('FINANCE_TIMEZONE', 'America/Sao_Paulo'),

    // Tempo sem uso até a sessão vencer no servidor. No navegador, o app sai
    // aos 30 minutos; os 5 a mais cobrem o intervalo entre os avisos de uso.
    'session' => [
        'browser_idle_minutes' => 35,
        'app_idle_minutes' => 30 * 24 * 60,
    ],
];
