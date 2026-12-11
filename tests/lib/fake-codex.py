"""Offline terminal peer. Real screen fixtures, synthetic timing, key and terminal-closure cases."""
import json
import os
from pathlib import Path
import select
import shutil
import signal
import sys
import termios
import time
import tty

base = Path(sys.argv[1])
name = Path(os.environ["RS_EVENTS"]).stem
log = base / "log" / name
if log.exists():
    shutil.rmtree(log)  # Each launch starts a fresh observation, even when the session name repeats.
log.mkdir(exist_ok=True)
(log / "argv").write_text(json.dumps(sys.argv[2:]))
(log / "status_path").write_text(os.environ.get("RS_STATUS", ""))
(log / "pid").write_text(str(os.getpid()))
how = (base / "how").read_text().strip().split()
kind = how[0]
version = how[1] if len(how) > 1 else "0.174.0"
fixtures = Path(__file__).resolve().parents[1] / "fixtures-codex"
signal.signal(signal.SIGHUP, signal.SIG_IGN)
if kind == "exit":
    print("fake codex exited immediately", flush=True)
    sys.exit(7)
fd = sys.stdin.fileno()
old = termios.tcgetattr(fd)
tty.setraw(fd)
alternate = "normal" not in how
if alternate:
    sys.stdout.write("\033[?1049h")
sys.stdout.write("\033[?2004h")  # tmux -p brackets only when the application enables bracketed paste.


def draw(screen):
    sys.stdout.write("\033[2J\033[H" + screen.replace("\n", "\r\n"))
    sys.stdout.flush()


def capture(stem):
    path = fixtures / version / (stem + "-200.screen")
    if not path.exists():
        path = fixtures / "0.174.0" / (stem + "-52.screen")
    return path.read_text()


ready = capture("ready")
pending = b""
pasted = None
draw_at = None
enters = 0
enter_times = []
terminal_open = True
if kind in ("hooks", "trust", "login"):
    draw(capture(kind))
elif kind == "update":
    draw((fixtures / "update-0.160.0.screen").read_text())
elif kind in ("unknown", "hup"):
    draw("Unknown Codex startup screen\n")  # Hand-made: unavailable screen/error.
else:
    draw(ready)
deadline = time.monotonic() + 55 if kind in ("hup", "hup-ready") else float("inf")
try:
    while not (base / "release").exists() and time.monotonic() < deadline:
        if not terminal_open:
            time.sleep(0.1)
            continue
        if draw_at and time.monotonic() >= draw_at:
            draw_at = None
            draw("› " + pasted.decode() + "\n\n  GPT-6-Luna low · ~/demo/project\n")
        readable, _, _ = select.select([fd], [], [], 0.1)
        if not readable:
            continue
        try:
            raw = os.read(fd, 65536)
        except OSError:
            raw = b""
        if not raw:
            if kind in ("hup", "hup-ready"):
                (log / "terminal-closed").touch()
                terminal_open = False
                continue
            break
        with (log / "keys").open("ab") as f:
            f.write(raw)
        pending += raw
        if kind == "hooks" and pending == b"3":
            pending = b""
            kind = "ready"
            draw(ready)
        elif kind == "update" and pending == b"\x1b":
            pending = b""
            kind = "ready"
            draw(ready)
        if b"\x1b[200~" in pending:
            start = pending.index(b"\x1b[200~") + 6
            if b"\x1b[201~" not in pending[start:]:
                continue
            end = pending.index(b"\x1b[201~", start)
            # tmux translates buffer newlines to CR. The TUI treats those as line breaks inside a bracketed paste.
            pasted = pending[start:end].replace(b"\r\n", b"\n").replace(b"\r", b"\n")
            (log / "paste").write_bytes(pasted)
            pending = pending[end + 6:]
            draw_at = time.monotonic() + (1.0 if kind == "slow" else 0.01)
            if kind == "never-draw":
                draw_at = None
        while b"\r" in pending:
            before, pending = pending.split(b"\r", 1)
            enters += 1
            enter_times.append(time.monotonic())
            (log / "enter_times").write_text(json.dumps(enter_times))
            (log / "enters").write_text(str(enters))
            if pasted is None or draw_at or kind in ("never-send", "never-draw"):
                continue
            if kind == "lost" and enters == 1:
                continue
            (log / "message").write_bytes(pasted)
            if kind == "approval-tricky":
                # Hand-made menu: quoted command text resembles a status, but the final key hint is authoritative.
                draw("› 1. Yes, proceed\n  2. No: command prints demo · /tmp/example\n  Press enter to confirm or esc to cancel\n")
            elif kind == "approval":
                draw(capture("approval"))
            else:
                draw("• Working (1s • esc to interrupt)\n" + ready)
finally:
    try:
        termios.tcsetattr(fd, termios.TCSANOW, old)
        sys.stdout.write("\033[?2004l")
        if alternate:
            sys.stdout.write("\033[?1049l")
    except OSError:
        pass  # A killed pane has no terminal to restore.
