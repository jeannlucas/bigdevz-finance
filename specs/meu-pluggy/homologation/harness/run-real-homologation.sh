#!/bin/sh
set -eu

if [ "$#" -ne 0 ] || [ ! -t 0 ] || [ ! -t 1 ] || [ ! -t 2 ]; then
    printf '%s\n' TTY_REQUIRED >&2
    exit 1
fi

REPO_ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"

exec docker run --rm -it \
    -v "${REPO_ROOT}:/app:ro" \
    -w /app/specs/meu-pluggy/homologation/harness \
    bigdevz-pluggy-homolog:php83 \
    sh -c '
        terminal_state=$(/bin/stty -g)
        restore_terminal() { /bin/stty "$terminal_state"; }
        trap restore_terminal EXIT INT TERM HUP
        /bin/stty -echo isig icanon intr "^C" eof "^D"
        php -d zend.exception_ignore_args=1 -d display_errors=0 -d log_errors=0 run-real-homologation.php
    '
