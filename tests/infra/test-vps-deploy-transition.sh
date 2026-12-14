#!/usr/bin/env bash
# ==============================================================================
# BigDev.Z Finance — Teste Automatizado de Transição de Deploy e Hardening SemVer
# Valida os 3 cenários obrigatórios:
# 1. Merge sem tag preserva a versão atual (deploy ignorado)
# 2. Tag válida implanta o SHA esperado e atualiza marcadores
# 3. Falha no deploy recupera a versão anterior e restaura o banco de dados
# ==============================================================================
set -euo pipefail

TEST_DIR=$(mktemp -d -t finance_deploy_test_XXXXXX)
SCRIPT_SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../scripts" && pwd)/vps-deploy.sh"

cleanup() {
  rm -rf "$TEST_DIR"
}
trap cleanup EXIT

MOCK_BIN="$TEST_DIR/bin"
mkdir -p "$MOCK_BIN"
export PATH="$MOCK_BIN:$PATH"

EVENTS_LOG="$TEST_DIR/events.log"
touch "$EVENTS_LOG"

# Mock do docker
cat << 'EOF' > "$MOCK_BIN/docker"
#!/usr/bin/env bash
echo "DOCKER: $*" >> "${TEST_EVENTS_LOG}"
if [[ "$1" == compose && "$*" == *"ps --status running -q"* ]]; then
  if [ "${MOCK_WRITER_RUNNING:-0}" = 1 ]; then echo writer; fi
  exit 0
fi
if [[ "$*" =~ ps ]]; then
  echo "bigdevz-finance-postgres-1"
  echo "bigdevz-finance-api-1"
  exit 0
fi
if [[ "$1" == "inspect" ]]; then
  if [ "${MOCK_INSPECT_FAIL:-0}" = "1" ]; then
    exit 1
  fi
  exit 0
fi
if [[ "$1" == "create" ]]; then
  echo "mock_cid_transition_123"
  exit 0
fi
if [[ "$1" == "cp" ]]; then
  dest="${@: -1}"
  mkdir -p "$dest"
  echo "<html>Transition</html>" > "$dest/index.html"
  echo "console.log('main');" > "$dest/main.dart.js"
  echo "console.log('bootstrap');" > "$dest/flutter_bootstrap.js"
  exit 0
fi
if [[ "$1" == "pull" ]]; then
  if [ "${MOCK_PULL_FAIL:-0}" = "1" ]; then
    echo "Error response from daemon: manifest unknown" >&2
    exit 1
  fi
  exit 0
fi
if [[ "$*" =~ pg_dump ]]; then
  if [ "${MOCK_DUMP_FAIL:-0}" = 1 ]; then
    echo "partial dump"
    exit 1
  fi
  echo "MOCK_DUMP_DATA_FOR_RESTORE"
  exit 0
fi
if [[ "$*" =~ pg_restore ]]; then
  if [[ "$*" == *"--list"* ]]; then
    cat >/dev/null
    exit 0
  fi
  echo "RESTORE: pg_restore called with $*" >> "${TEST_EVENTS_LOG}"
  exit 0
fi
if [ "${MOCK_DOCKER_FAIL:-0}" = "1" ]; then
  exit 1
fi
exit 0
EOF
chmod +x "$MOCK_BIN/docker"

# Mock do curl para healthcheck
cat << 'EOF' > "$MOCK_BIN/curl"
#!/usr/bin/env bash
if [ "${MOCK_CURL_FAIL:-0}" = "1" ]; then
  echo "500"
  exit 1
fi
echo "200"
exit 0
EOF
chmod +x "$MOCK_BIN/curl"

# Mock do flock
cat << 'EOF' > "$MOCK_BIN/flock"
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$MOCK_BIN/flock"

# Mock do notify-deploy
cat << 'EOF' > "$MOCK_BIN/notify-deploy"
#!/usr/bin/env bash
echo "NOTIFY: $*" >> "${TEST_EVENTS_LOG}"
exit 0
EOF
chmod +x "$MOCK_BIN/notify-deploy"

export TEST_EVENTS_LOG="$EVENTS_LOG"

# 1. Criar repositório Upstream bare (simulando GitHub origin)
UPSTREAM_DIR="$TEST_DIR/upstream.git"
git init --bare "$UPSTREAM_DIR" >/dev/null 2>&1
git -C "$UPSTREAM_DIR" symbolic-ref HEAD refs/heads/main >/dev/null 2>&1

# 2. Criar repositório clone para semear origin/main
INIT_REPO="$TEST_DIR/init-repo"
git clone "$UPSTREAM_DIR" "$INIT_REPO" >/dev/null 2>&1
(
  cd "$INIT_REPO"
  git config user.name "Tester"
  git config user.email "tester@bigdevz.com"
  git config commit.gpgsign false

  # Base commit
  git commit --allow-empty -m "chore: base" >/dev/null 2>&1
  git checkout -b branch-initial >/dev/null 2>&1
  git commit --allow-empty -m "feat: initial feature" >/dev/null 2>&1
  git checkout -B main >/dev/null 2>&1
  git merge --no-ff branch-initial -m "Merge pull request #1 into main" >/dev/null 2>&1
  git tag v1.0.0
  git push origin main --tags >/dev/null 2>&1
)
UPSTREAM_INITIAL_SHA=$(cd "$INIT_REPO" && git rev-parse HEAD)

# 3. Criar repositório alvo (simulando /srv/finance)
REPO_DIR="$TEST_DIR/srv/finance"
git clone "$UPSTREAM_DIR" "$REPO_DIR" >/dev/null 2>&1
(
  cd "$REPO_DIR"
  git config user.name "Tester"
  git config user.email "tester@bigdevz.com"
  git config commit.gpgsign false
)

mkdir -p "$REPO_DIR/scripts"
cp "$SCRIPT_SRC" "$REPO_DIR/scripts/vps-deploy.sh"
chmod +x "$REPO_DIR/scripts/vps-deploy.sh"
touch "$REPO_DIR/docker-compose.production.yml"

VAR_LIB="$TEST_DIR/var/lib/vps-deploy/bigdevz-finance"
mkdir -p "$VAR_LIB"
echo "v1.0.0" > "$VAR_LIB/implantado_tag"
echo "$UPSTREAM_INITIAL_SHA" > "$VAR_LIB/implantado"

SANDBOX_SCRIPT="$TEST_DIR/vps-deploy-sandbox"
sed \
  -e "s|TARGET_DIR=\"\${TARGET_DIR:-/srv/finance}\"|TARGET_DIR=\"\${TARGET_DIR:-$REPO_DIR}\"|g" \
  -e "s|/var/lock/vps-deploy-finance.lock|$TEST_DIR/lock|g" \
  -e "s|/var/lib/vps-deploy/bigdevz-finance|$VAR_LIB|g" \
  -e "s|HEALTH_TIMEOUT=\"\${HEALTH_TIMEOUT:-30}\"|HEALTH_TIMEOUT=\"\${HEALTH_TIMEOUT:-2}\"|g" \
  "$REPO_DIR/scripts/vps-deploy.sh" > "$SANDBOX_SCRIPT"
chmod +x "$SANDBOX_SCRIPT"
mkdir -p "$TEST_DIR/lib" "$REPO_DIR/scripts/lib"
cp "$(dirname "$SCRIPT_SRC")/lib/sentinela-notify.sh" "$TEST_DIR/lib/sentinela-notify.sh"
cp "$(dirname "$SCRIPT_SRC")/lib/sentinela-notify.sh" "$REPO_DIR/scripts/lib/sentinela-notify.sh"
emits() { grep "DOCKER: exec sentinela-api-prod sentinela-emit" "$EVENTS_LOG" || true; }

echo "=========================================================="
echo "  BigDev.Z Finance — Teste de Transição e Gatilho SemVer   "
echo "=========================================================="

# ------------------------------------------------------------------------------
# Cenário 1: Merge na main sem tag preserva a versão atual (deploy ignorado)
# ------------------------------------------------------------------------------
echo -n "🧪 Cenário 1: Merge na main sem tag preserva a versão atual .. "
(
  cd "$INIT_REPO"
  git checkout -b dev-pr-sem-tag >/dev/null 2>&1
  git commit --allow-empty -m "feat: alteracao sem tag" >/dev/null 2>&1
  git checkout main >/dev/null 2>&1
  git merge --no-ff dev-pr-sem-tag -m "Merge pull request #2 into main" >/dev/null 2>&1
  git push origin main >/dev/null 2>&1
)
> "$EVENTS_LOG"
bash "$SANDBOX_SCRIPT" >/dev/null 2>&1

if [ "$(cat "$VAR_LIB/implantado_tag")" != "v1.0.0" ]; then
  echo "❌ FALHOU (marcador implantado_tag foi alterado indevidamente)"
  exit 1
fi
if [ "$(cat "$VAR_LIB/implantado")" != "$UPSTREAM_INITIAL_SHA" ]; then
  echo "❌ FALHOU (marcador implantado foi alterado indevidamente)"
  exit 1
fi
if [ "$(cd "$REPO_DIR" && git rev-parse HEAD)" != "$UPSTREAM_INITIAL_SHA" ]; then
  echo "❌ FALHOU (HEAD local mudou sem tag)"
  exit 1
fi
echo "✅ PASSOU"

# ------------------------------------------------------------------------------
# Cenário 2: Exigência Estrita de Digest Imutável e Implantação com --no-build
# ------------------------------------------------------------------------------
echo -n "🧪 Cenário 2: Exigência de digest e implantação com --no-build .. "
(
  cd "$INIT_REPO"
  git tag -a v1.0.1 -m "Release formal v1.0.1"
  git push origin main --tags >/dev/null 2>&1
)
EXPECTED_SHA=$(cd "$INIT_REPO" && git rev-parse HEAD)
TEST_DIGEST="bigdevz/finance-api@sha256:88a6a8244a3beb94335d850c806cf1e636d8c646c578812f509551282b6a1fe2"
VALID_WEB_HASH="ca7dc00a8cc0ab0d105d2ae2bc85220d70ad590072169071248dd0538668c9bf"

# 2.1 Testar que deploy sem digest é rejeitado antes de parar escritores
> "$EVENTS_LOG"
set +e
bash "$SANDBOX_SCRIPT" --tag v1.0.1 --web-hash "$VALID_WEB_HASH" >/dev/null 2>&1
MISSING_DIGEST_EXIT=$?
set -e
if [ "$MISSING_DIGEST_EXIT" -eq 0 ]; then
  echo "❌ FALHOU (Deploy sem digest deveria ter falhado com exit code 1)"
  exit 1
fi
if grep -q "stop api scheduler" "$EVENTS_LOG"; then
  echo "❌ FALHOU (Deploy sem digest alterou serviços/parou escritores)"
  exit 1
fi

# 2.2 Testar que deploy com digest vazio é rejeitado antes de parar escritores
> "$EVENTS_LOG"
set +e
bash "$SANDBOX_SCRIPT" --tag v1.0.1 --digest "" --web-hash "$VALID_WEB_HASH" >/dev/null 2>&1
EMPTY_DIGEST_EXIT=$?
set -e
if [ "$EMPTY_DIGEST_EXIT" -eq 0 ]; then
  echo "❌ FALHOU (Deploy com digest vazio deveria ter falhado com exit code 1)"
  exit 1
fi
if grep -q "stop api scheduler" "$EVENTS_LOG"; then
  echo "❌ FALHOU (Deploy com digest vazio alterou serviços/parou escritores)"
  exit 1
fi

# 2.3 Testar que tag isolada (ex: :prod ou v1.0.1) é rejeitada antes de parar escritores
> "$EVENTS_LOG"
set +e
bash "$SANDBOX_SCRIPT" --tag v1.0.1 --digest "bigdevz/finance-api:prod" --web-hash "$VALID_WEB_HASH" >/dev/null 2>&1
TAG_DIGEST_EXIT=$?
set -e
if [ "$TAG_DIGEST_EXIT" -eq 0 ]; then
  echo "❌ FALHOU (Deploy com tag isolada deveria ter falhado)"
  exit 1
fi
if grep -q "stop api scheduler" "$EVENTS_LOG"; then
  echo "❌ FALHOU (Deploy com tag isolada alterou serviços/parou escritores)"
  exit 1
fi

# 2.4 Testar que sha256 puro sem repositório é rejeitado antes de parar escritores
> "$EVENTS_LOG"
set +e
bash "$SANDBOX_SCRIPT" --tag v1.0.1 --digest "sha256:88a6a8244a3beb94335d850c806cf1e636d8c646c578812f509551282b6a1fe2" --web-hash "$VALID_WEB_HASH" >/dev/null 2>&1
PURE_SHA_EXIT=$?
set -e
if [ "$PURE_SHA_EXIT" -eq 0 ]; then
  echo "❌ FALHOU (Deploy com sha256 puro sem repositório deveria ter falhado)"
  exit 1
fi
if grep -q "stop api scheduler" "$EVENTS_LOG"; then
  echo "❌ FALHOU (Deploy com sha256 puro alterou serviços/parou escritores)"
  exit 1
fi

# 2.5 Testar que repositório não autorizado é rejeitado antes de parar escritores
> "$EVENTS_LOG"
set +e
bash "$SANDBOX_SCRIPT" --tag v1.0.1 --digest "unauthorized/finance-api@sha256:88a6a8244a3beb94335d850c806cf1e636d8c646c578812f509551282b6a1fe2" --web-hash "$VALID_WEB_HASH" >/dev/null 2>&1
UNAUTH_REPO_EXIT=$?
set -e
if [ "$UNAUTH_REPO_EXIT" -eq 0 ]; then
  echo "❌ FALHOU (Deploy com repositório não autorizado deveria ter falhado)"
  exit 1
fi
if grep -q "stop api scheduler" "$EVENTS_LOG"; then
  echo "❌ FALHOU (Deploy com repositório não autorizado alterou serviços/parou escritores)"
  exit 1
fi

# 2.6 Testar que imagem indisponível (pull falha no registro) é rejeitada antes de parar escritores
> "$EVENTS_LOG"
export MOCK_INSPECT_FAIL=1
export MOCK_PULL_FAIL=1
set +e
bash "$SANDBOX_SCRIPT" --tag v1.0.1 --digest "$TEST_DIGEST" --web-hash "$VALID_WEB_HASH" >/dev/null 2>&1
UNAVAIL_IMAGE_EXIT=$?
set -e
unset MOCK_INSPECT_FAIL
unset MOCK_PULL_FAIL
if [ "$UNAVAIL_IMAGE_EXIT" -eq 0 ]; then
  echo "❌ FALHOU (Deploy com imagem indisponível no registro deveria ter falhado)"
  exit 1
fi
if grep -q "stop api scheduler" "$EVENTS_LOG"; then
  echo "❌ FALHOU (Deploy com imagem indisponível alterou serviços/parou escritores)"
  exit 1
fi
if grep -Eq ' run --rm |migrate' "$EVENTS_LOG"; then
  echo "❌ FALHOU (Deploy com imagem indisponível executou migrações)"
  exit 1
fi

# 2.7 Deploy com tag válida e digest aprovado do registro
> "$EVENTS_LOG"
bash "$SANDBOX_SCRIPT" --tag v1.0.1 --digest "$TEST_DIGEST" --web-hash "$VALID_WEB_HASH" >/dev/null 2>&1

if [ "$(cat "$VAR_LIB/implantado_tag")" != "v1.0.1" ]; then
  echo "❌ FALHOU (implantado_tag não foi atualizado para v1.0.1)"
  exit 1
fi
if [ "$(cat "$VAR_LIB/implantado")" != "$EXPECTED_SHA" ]; then
  echo "❌ FALHOU (implantado não foi atualizado para $EXPECTED_SHA)"
  exit 1
fi
if [ "$(cat "$VAR_LIB/implantado_digest")" != "$TEST_DIGEST" ]; then
  echo "❌ FALHOU (implantado_digest não foi atualizado para $TEST_DIGEST)"
  exit 1
fi
if [ "$(cd "$REPO_DIR" && git rev-parse HEAD)" != "$EXPECTED_SHA" ]; then
  echo "❌ FALHOU (HEAD local diverge do commit esperado $EXPECTED_SHA)"
  exit 1
fi
if ! grep -q "DOCKER: compose --env-file .env.production -f docker-compose.production.yml up -d --no-build api scheduler" "$EVENTS_LOG"; then
  echo "❌ FALHOU (Comando docker compose up --no-build não foi emitido)"
  exit 1
fi
CORRELATIONS=$(emits | grep -oE -- "--correlation [^ ]+" | sort -u | wc -l | tr -d ' ')
if [ "$(emits | grep -c -- "--type deploy.started")" -ne 1 ] || [ "$(emits | grep -c -- "--type deploy.succeeded")" -ne 1 ] ||
   [ "$CORRELATIONS" -ne 1 ] || ! emits | grep -q -- "--project bigdevz-finance --env prod"; then
  echo "❌ FALHOU (Sentinela: sucesso sem par iniciado/realizado com o mesmo correlation_id)"
  exit 1
fi
echo "✅ PASSOU"

# ------------------------------------------------------------------------------
# Cenário 3: Falha pós-migração bloqueia novos deploys e preserva o snapshot
# ------------------------------------------------------------------------------
echo -n "🧪 Cenário 3: Falha pós-migração bloqueia novos deploys e preserva o snapshot .. "
(
  cd "$INIT_REPO"
  git checkout -b dev-pr-falha >/dev/null 2>&1
  git commit --allow-empty -m "feat: alteracao com bug no healthcheck" >/dev/null 2>&1
  git checkout main >/dev/null 2>&1
  git merge --no-ff dev-pr-falha -m "Merge pull request #3 into main" >/dev/null 2>&1
  git tag -a v1.0.2 -m "Release com falha v1.0.2"
  git push origin main --tags >/dev/null 2>&1
)

> "$EVENTS_LOG"
export MOCK_WRITER_RUNNING=1
if bash "$SANDBOX_SCRIPT" --tag v1.0.2 --digest "$TEST_DIGEST" --web-hash "$VALID_WEB_HASH" >/dev/null 2>&1; then
  echo "Deploy prosseguiu com escritor ativo." >&2
  exit 1
fi
unset MOCK_WRITER_RUNNING
if grep -q 'pg_dump' "$EVENTS_LOG"; then
  echo "Backup iniciado com escritor ativo." >&2
  exit 1
fi
> "$EVENTS_LOG"
export MOCK_DUMP_FAIL=1
if bash "$SANDBOX_SCRIPT" --tag v1.0.2 --digest "$TEST_DIGEST" --web-hash "$VALID_WEB_HASH" >/dev/null 2>&1; then
  echo "Backup com erro e saída parcial foi aceito." >&2
  exit 1
fi
unset MOCK_DUMP_FAIL
if grep -Eq ' run --rm |migrate' "$EVENTS_LOG"; then
  echo "Deploy prosseguiu para migrações apesar da falha no backup." >&2
  exit 1
fi
> "$EVENTS_LOG"
export MOCK_CURL_FAIL=1
set +e
bash "$SANDBOX_SCRIPT" --tag v1.0.2 --digest "$TEST_DIGEST" --web-hash "$VALID_WEB_HASH" >/dev/null 2>&1
DEPLOY_EXIT=$?
set -e
export MOCK_CURL_FAIL=0
if ! emits | grep -q -- "--type deploy.failed" || ! emits | grep -q -- "--severity critical" ||
   emits | grep -q -- "--type deploy.succeeded"; then
  echo "❌ FALHOU (Sentinela: falha pós-migração não gerou deploy.failed crítico)"
  exit 1
fi

if [ "$DEPLOY_EXIT" -eq 0 ]; then
  echo "❌ FALHOU (Deploy deveria ter falhado com exit code diferente de zero)"
  exit 1
fi

# Valida que marcadores foram PRESERVADOS na versão estável anterior (v1.0.1 / EXPECTED_SHA)
if [ "$(cat "$VAR_LIB/implantado_tag")" != "v1.0.1" ]; then
  echo "❌ FALHOU (implantado_tag não preservou a versão anterior)"
  exit 1
fi
if [ "$(cat "$VAR_LIB/implantado")" != "$EXPECTED_SHA" ]; then
  echo "❌ FALHOU (implantado não preservou o commit estável anterior)"
  exit 1
fi

# Valida que o HEAD local retornou para o commit estável anterior
if [ ! -s "$VAR_LIB/recuperacao_pendente" ]; then
  echo "❌ FALHOU (recuperação pendente não registrada)"
  exit 1
fi
if grep -q "RESTORE: pg_restore called with" "$EVENTS_LOG"; then
  echo "❌ FALHOU (restauração destrutiva disparada automaticamente)"
  exit 1
fi
> "$EVENTS_LOG"
if bash "$SANDBOX_SCRIPT" --tag v1.0.2 --digest "$TEST_DIGEST" --web-hash "$VALID_WEB_HASH" >/dev/null 2>&1 || [ -s "$EVENTS_LOG" ]; then
  echo "❌ FALHOU (nova tentativa prosseguiu com recuperação pendente)"
  exit 1
fi
echo "✅ PASSOU"

echo "=========================================================="
echo "🎉 Todos os 3 cenários de transição passaram 100% no Finance!"
echo "=========================================================="
exit 0
