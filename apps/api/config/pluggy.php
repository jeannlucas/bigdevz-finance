<?php

return [
    /*
    |--------------------------------------------------------------------------
    | Feature Flag e Restrições Contratuais (BYOC)
    |--------------------------------------------------------------------------
    | Desabilitado por padrão. Uso individual do proprietário só é liberado
    | quando enabled=true e usuário autorizado. Convidados permanecem bloqueados
    | até validação contratual do modelo BYOC.
    */
    'enabled' => (bool) env('PLUGGY_ENABLED', false),
    'allow_guests' => (bool) env('PLUGGY_ALLOW_GUESTS', false),
    'allowed_owner_emails' => array_values(array_filter(array_map(
        static fn (string $email): string => strtolower(trim($email)),
        explode(',', (string) env('PLUGGY_ALLOWED_OWNER_EMAILS', ''))
    ))),

    /*
    |--------------------------------------------------------------------------
    | API Oficial Pluggy
    |--------------------------------------------------------------------------
    */
    'base_url' => rtrim((string) env('PLUGGY_API_BASE_URL', 'https://api.pluggy.ai'), '/'),
    'synthetic_transport' => (bool) env('PLUGGY_SYNTHETIC_TRANSPORT', false),
    'timeout_seconds' => (int) env('PLUGGY_TIMEOUT_SECONDS', 15),
    'max_retries' => (int) env('PLUGGY_MAX_RETRIES', 3),
    'max_pages_per_sync' => (int) env('PLUGGY_MAX_PAGES_PER_SYNC', 50),
    'page_size' => (int) env('PLUGGY_PAGE_SIZE', 100),

    /*
    |--------------------------------------------------------------------------
    | Criptografia Dedicada e Versionada (DEC-PLG-021)
    |--------------------------------------------------------------------------
    */
    'encryption_key' => env('PLUGGY_ENCRYPTION_KEY'),
    'encryption_key_version' => (int) env('PLUGGY_ENCRYPTION_KEY_VERSION', 1),
    'encryption_keys' => array_filter([
        1 => env('PLUGGY_ENCRYPTION_KEY_V1', env('PLUGGY_ENCRYPTION_KEY')),
        2 => env('PLUGGY_ENCRYPTION_KEY_V2'),
        3 => env('PLUGGY_ENCRYPTION_KEY_V3'),
    ], static fn ($value): bool => is_string($value) && trim($value) !== ''),

    /*
    |--------------------------------------------------------------------------
    | Limites Operacionais e Agendamento
    |--------------------------------------------------------------------------
    */
    'max_items_per_user' => (int) env('PLUGGY_MAX_ITEMS_PER_USER', 5),
    'sync_interval_hours' => (int) env('PLUGGY_SYNC_INTERVAL_HOURS', 6),
    'manual_sync_cooldown_seconds' => (int) env('PLUGGY_MANUAL_SYNC_COOLDOWN_SECONDS', 300),
    // Folga larga: se o banco ficar dias sem atualizar no Meu Pluggy, nada se perde.
    // Repetidos são descartados pelo identificador da transação.
    'incremental_overlap_days' => (int) env('PLUGGY_INCREMENTAL_OVERLAP_DAYS', 30),
];
