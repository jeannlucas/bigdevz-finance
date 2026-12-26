# shellcheck shell=bash
# ==============================================================================
# Avisos de deploy para o Sentinela (jeannlucas/bigdevz-sentinela).
# Envia eventos assinados via `docker exec <container> sentinela-emit`.
# NUNCA interrompe o deploy: qualquer falha é ignorada. Desligar: SENTINELA_ENABLED=false
# ==============================================================================
SENTINELA_CONTAINER="${SENTINELA_CONTAINER:-sentinela-api-prod}"
SENTINELA_PROJECT="${SENTINELA_PROJECT:-bigdevz-finance}"
SENTINELA_ENV="${SENTINELA_ENV:-prod}"
SENTINELA_CORRELATION="${SENTINELA_CORRELATION:-}"

# Uso: sentinela_notify <tipo> <título> [argumentos extras do sentinela-emit...]
sentinela_notify() {
  [ "${SENTINELA_ENABLED:-true}" = "false" ] && return 0
  command -v docker >/dev/null 2>&1 || return 0
  local type="$1" title="$2"
  shift 2
  local -a cmd=(docker exec "$SENTINELA_CONTAINER" sentinela-emit
    --project "$SENTINELA_PROJECT" --env "$SENTINELA_ENV" --type "$type" --title "$title")
  [ -n "$SENTINELA_CORRELATION" ] && cmd+=(--correlation "$SENTINELA_CORRELATION")
  [ -n "${SENTINELA_RUN_URL:-}" ] && cmd+=(--link "Ver execução=$SENTINELA_RUN_URL")
  if command -v timeout >/dev/null 2>&1; then
    timeout 10 "${cmd[@]}" "$@" >/dev/null 2>&1 || true
  else
    "${cmd[@]}" "$@" >/dev/null 2>&1 || true
  fi
  return 0
}

# Responsável pelo deploy: GitHub Actions (GITHUB_ACTOR) ou usuário da VPS.
sentinela_actor() {
  printf '%s' "${SENTINELA_ACTOR:-${GITHUB_ACTOR:-$(id -un 2>/dev/null || echo desconhecido)}}"
}
