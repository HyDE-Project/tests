"""mediaplayer.py must exit on SIGTERM even when it cannot write to stdout.

Its signal handler blanks the Waybar module before exiting. That write fails
when Waybar has already closed the pipe (BrokenPipeError) and when the signal
interrupts another write to stdout (RuntimeError, re-entrant call). PyGObject
prints an exception that escapes the handler and keeps the main loop running, so
the script never exits.

PyGObject and Playerctl are not needed: `gi` is stubbed with a main loop that
does not swallow anything, so an escaped exception ends the script with a
traceback and a non-zero exit code, and the check fails on that.
"""

from __future__ import annotations

import os
import pathlib
import signal
import subprocess
import sys
import tempfile
import time

REPO_ROOT = pathlib.Path(os.environ.get("REPO_ROOT", ".")).resolve()
SCRIPT = REPO_ROOT / "Configs/.local/lib/hyde/mediaplayer.py"
TIMEOUT = 5

CHILD = r"""
import runpy, sys, time, types

script, case = sys.argv[1:3]

class MainLoop:
    def run(self):
        while True:
            if case == "busy":  # one line larger than a pipe holds
                sys.stdout.write("x" * 200_000 + "\n")
                sys.stdout.flush()
            time.sleep(0.05)

class PlayerManager:
    props = types.SimpleNamespace(player_names=[], players=[])
    def connect(self, *args):
        pass

gi = types.ModuleType("gi")
gi.require_version = lambda *args: None
gi.repository = types.ModuleType("gi.repository")
gi.repository.GLib = types.SimpleNamespace(MainLoop=MainLoop, timeout_add_seconds=lambda *args: 0)
gi.repository.Playerctl = types.SimpleNamespace(PlayerManager=PlayerManager)
sys.modules.update({"gi": gi, "gi.repository": gi.repository})

sys.argv = [script]
runpy.run_path(script, run_name="__main__")
"""


def check(case: str, home: str) -> str | None:
    """Return what went wrong, or None."""
    env = {**os.environ, "HOME": home, "PYTHONDONTWRITEBYTECODE": "1", "PYTHONPATH": str(SCRIPT.parent)}
    for name in ("STATE", "CACHE", "CONFIG", "DATA"):
        env[f"XDG_{name}_HOME"] = f"{home}/{name.lower()}"
    env.pop("LOG_LEVEL", None)

    child = subprocess.Popen(
        [sys.executable, "-c", CHILD, str(SCRIPT), case],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env,
    )
    try:
        first = child.stdout.readline()
        if not first.startswith(b"{"):
            return f"no JSON on start: {first!r} {child.stderr.read()[-300:]!r}"
        if case == "closed":
            child.stdout.close()
            child.stdout = None
        elif case == "busy":
            time.sleep(0.5)  # let the write fill the pipe and block
        child.send_signal(signal.SIGTERM)
        out, err = child.communicate(timeout=TIMEOUT)
    except subprocess.TimeoutExpired:
        return f"still running {TIMEOUT}s after SIGTERM"
    finally:
        child.kill()
        child.wait()
    if child.returncode != 0:
        last = err.decode(errors="replace").strip().splitlines()[-1:]
        return f"the signal handler let an exception escape: {''.join(last)}"
    if case == "open" and out != b"\n":
        return f"the module is not blanked on exit, last output was {out!r}"
    return None


CASES = {
    "open": "Waybar is still reading",
    "closed": "Waybar has closed the pipe",
    "busy": "the signal interrupts a write",
}

failed = False
with tempfile.TemporaryDirectory() as home:
    for case, meaning in CASES.items():
        problem = check(case, home)
        if problem:
            failed = True
            print(f"{meaning}: {problem}")
sys.exit(failed)
