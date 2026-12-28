#!/bin/sh
# Inicialização do runtime da API e dos comandos Artisan.
set -eu

# Em produção o código vem de um volume que preserva vendor e bootstrap/cache
# entre releases. A imagem traz as bibliotecas do composer.lock da release; aqui
# elas substituem as do volume, sem rede. Vale já na migração, que roda antes da
# API. A troca só acontece depois da cópia completa.
RELEASE_VENDOR="${RELEASE_VENDOR:-/opt/finance/vendor}"
SYNCED=0
if [ "${APP_ENV:-}" = production ] && [ -f "$RELEASE_VENDOR/.release-lock" ] &&
    ! cmp -s "$RELEASE_VENDOR/.release-lock" vendor/.release-lock; then
    rm -rf vendor.novo vendor.anterior
    cp -R "$RELEASE_VENDOR" vendor.novo
    if [ -d vendor ]; then mv vendor vendor.anterior; fi
    mv vendor.novo vendor
    rm -rf vendor.anterior
    SYNCED=1
    echo "Bibliotecas atualizadas para as da release."
fi

if [ ! -f vendor/autoload.php ]; then
    composer install --no-interaction --prefer-dist
fi

# Sem .env local, usa uma chave efêmera só em memória. A API autentica por
# token Sanctum e não depende de dados criptografados com APP_KEY.
if [ -z "${APP_KEY:-}" ] && ! grep -qs '^APP_KEY=base64:' .env; then
    APP_KEY="base64:$(php -r 'echo base64_encode(random_bytes(32));')"
    export APP_KEY
fi

# Os caches de pacotes da release anterior podem citar bibliotecas que não
# existem mais, o que impediria o próprio artisan de iniciar.
if [ "$SYNCED" -eq 1 ]; then
    rm -f bootstrap/cache/packages.php bootstrap/cache/services.php
    php artisan package:discover
fi

# O volume /app preserva bootstrap/cache entre releases: refaz antes de usar.
if [ "${APP_ENV:-}" = production ] && [ "${1:-}" = php ] && [ "${2:-}" = artisan ]; then
    case "${3:-}" in
        serve | migrate)
            php artisan config:cache
            php artisan route:cache
            ;;
    esac
fi

exec "$@"
