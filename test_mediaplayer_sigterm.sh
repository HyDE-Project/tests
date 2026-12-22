#!/usr/bin/env sh
# mediaplayer.py has to exit on SIGTERM whatever state its stdout is in. If it
# survives, it keeps Waybar's unit alive (ExitType=cgroup): a restart waits 90
# seconds for it, and after a Waybar crash systemd never starts the bar again.

. "$(dirname -- "$0")/lib/common.sh"

if ! command -v python3 >/dev/null 2>&1; then
    skip "python3 is not installed"
    finish
fi

python3 "$TESTS_DIR/python/check_mediaplayer_sigterm.py" ||
    fail "mediaplayer.py does not reliably exit on SIGTERM"

finish
