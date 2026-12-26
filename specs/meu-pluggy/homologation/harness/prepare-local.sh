#!/bin/sh
set -eu

if [ "$#" -ne 0 ] || [ ! -t 0 ] || [ ! -t 1 ] || [ ! -t 2 ]; then
    printf '%s\n' TTY_REQUIRED >&2
    exit 1
fi

terminal_state=$(/bin/stty -g)
restore_terminal() { /bin/stty "$terminal_state"; }
trap restore_terminal EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP
trap 'exit 148' TSTP
/bin/stty -echo isig icanon -noflsh intr '^C' eof '^D' susp '^Z'
cd "$(dirname "$0")"
php -d zend.exception_ignore_args=1 -d display_errors=0 -d log_errors=0 prepare.php
