"""Exercita a entrada protegida em PTY real usando PHP local ou container sem rede."""

import errno
import os
import pty
import select
import sys
import time

MARKERS = (
    b"synthetic-terminal-id",
    b"synthetic-terminal-secret",
    b"00000000-0000-4000-8000-000000000020",
    b"00000000-0000-4000-8000-000000000021",
)
COMMAND = sys.argv[1:]


def scenario(mode):
    pid, terminal = pty.fork()
    if pid == 0:
        os.execvp(COMMAND[0], COMMAND)
    transcript = bytearray()
    deadline = time.monotonic() + 20

    def until(text):
        while text not in transcript:
            remaining = deadline - time.monotonic()
            if remaining <= 0 or not select.select([terminal], [], [], remaining)[0]:
                raise AssertionError("TIMEOUT")
            try:
                chunk = os.read(terminal, 4096)
            except OSError as error:
                if error.errno == errno.EIO:
                    raise AssertionError("PTY_CLOSED") from None
                raise
            if not chunk:
                raise AssertionError("PTY_CLOSED")
            transcript.extend(chunk)

    try:
        until(b"Digite SIM")
        os.write(terminal, b"SIM\n")
        until(b"Client ID")
        os.write(terminal, MARKERS[0] + b"\n")
        until(b"Client Secret")
        if mode == "cancel":
            os.write(terminal, MARKERS[1])
            os.write(terminal, b"\x03")
        else:
            os.write(terminal, MARKERS[1] + b"\n")
            until(b"Item ID")
            os.write(terminal, MARKERS[2] + b"\n")
            until(b"Account ID")
            os.write(terminal, MARKERS[3] + b"\n")
            until(b"PREPARATION_ONLY")
        until(b"TTY_RESTORED")
        assert all(marker not in transcript for marker in MARKERS)
        if mode == "cancel":
            assert b"PREPARATION_ONLY" not in transcript
    finally:
        os.close(terminal)
        os.waitpid(pid, 0)


for case in ("success", "cancel"):
    scenario(case)
    print(f"PASS PTY {case}")
