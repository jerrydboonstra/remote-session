"""Offline terminal peer. Real screen fixtures, synthetic timing, key and terminal-closure cases."""
import json
import os
from pathlib import Path
import select
import shutil
import signal
import subprocess  # nosec B404 - the test fake resizes its own tmux window without a shell
import sys
import termios
import textwrap
import time
import tty

base = Path(sys.argv[1])
args = sys.argv[2:]
# Noninteractive probes must return before the terminal peer opens a TTY.
if args == ["--version"] or args == ["login", "status"]:
    with (base / "preflight-calls.jsonl").open("a") as f:
        f.write(json.dumps({"args": args, "home": os.environ.get("HOME"),
                            "codex_home": os.environ.get("CODEX_HOME")}) + "\n")
    if args == ["--version"]:
        if (base / "version-noise").exists():
            print("private-account@example.invalid organization-private account-private")
            print("private-status-stderr", file=sys.stderr)
        sample = base / "version-text"
        print(sample.read_text().strip() if sample.exists() else "codex-cli 0.174.0")
        sys.exit(0)
    print("private-account@example.invalid organization-private account-private")
    print("private-status-stderr", file=sys.stderr)
    sys.exit(int((base / "login-exit").read_text()))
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
    columns = 52 if os.get_terminal_size(fd).columns <= 52 else 200
    path = fixtures / version / f"{stem}-{columns}.screen"
    if not path.exists():
        path = fixtures / "0.174.0" / (stem + "-52.screen")
    return path.read_text()


def wrapped(text):
    columns = os.get_terminal_size(fd).columns
    result = []
    for index, line in enumerate(text.lstrip("\n").split("\n")):
        result.extend(textwrap.wrap(line, width=columns, initial_indent="› " if index == 0 else "  ", subsequent_indent="  ", replace_whitespace=False) or ["  "])
    return "\n".join(result)


ready = capture("ready")
empty_composer = "────────────────────────────────────────────────────\n› Ask Codex to do anything\n────────────────────────────────────────────────────\n  GPT-6-Luna low · ~/demo/project\n"
pending = b""
pasted = None
draw_at = None
enters = 0
enter_times = []
messages = []
paste_count = 0
paste_enters = 0
control_seen = None
finish_at = None
hint_at = None
last_drawing = ready
(log / "messages.json").write_text("[]")
script = {}  # a control may script the screens after the paste, Tab and Enter; {text} is the pasted text
tabs = 0


def scripted(key):
    text = pasted.decode().replace("\n", "\n  ")
    draw(script[key].replace("{text}", text))

terminal_open = True
if kind in ("hooks", "trust", "login"):
    draw(capture(kind))
elif kind == "update":
    draw((fixtures / "update-0.160.0.screen").read_text())
elif kind == "model-retirement":
    draw((fixtures / "model-retirement-0.177.4.screen").read_text())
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
        control = base / "control" / (name + ".json")
        if control.exists():
            text = control.read_text()
            if text != control_seen:
                settings = json.loads(text)
                control_seen = text
                kind = settings.get("kind", kind)
                script = settings.get("script", {})
                finish_at = None
                hint_at = None
                draw_at = None
                last_drawing = Path(settings["screen"]).read_text() if "screen" in settings else capture("ready")
                draw(last_drawing)
                (log / "control-applied").write_text(text)
        if finish_at and time.monotonic() >= finish_at:
            finish_at = None
            draw(last_drawing)
        if hint_at and time.monotonic() >= hint_at:
            hint_at = None
            draw("────────────────────────────────────────────────────\n" + wrapped(pasted.decode()) + "\n────────────────────────────────────────────────────\n")
        if draw_at and time.monotonic() >= draw_at:
            draw_at = None
            if "paste" in script:
                scripted("paste")
            elif kind == "send-too-tall":
                draw("› older sent message\n• Older answer\n" + "  clipped draft line\n" * 40)
            elif kind == "send-approval-before-enter":
                draw(capture("approval"))
            elif kind in ("send-hint-delay", "send-hint-forever", "send-footerless"):
                hint = "\n  tab to queue message" if kind != "send-footerless" else ""
                draw("────────────────────────────────────────────────────\n" + wrapped(pasted.decode()) + "\n────────────────────────────────────────────────────" + hint + "\n")
                if kind == "send-hint-delay":
                    hint_at = time.monotonic() + 3
            elif kind == "send-scrolled" or kind == "send-scrolled-busy":
                draw("────────────────────────────────────────────────────\n› [Pasted Content " + str(len(pasted.decode())) + " chars]\n────────────────────────────────────────────────────\n  GPT-6-Luna low · ~/demo/project\n")
            else:
                prefix = "• Working (7s • esc to interrupt)\n" if kind.startswith("busy-draft") or kind == "send-busy-draft" else ""
                mixed = "\n  private words" if kind == "send-mixed" else ""
                body = wrapped(pasted.decode() + mixed) if kind.startswith("send-") else "› " + pasted.decode() + mixed
                draw(prefix + body + "\n\n  GPT-6-Luna low · ~/demo/project\n")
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
            paste_count += 1
            (log / "paste-time").write_text(str(time.monotonic()))
            paste_enters = 0
            (log / "paste-count").write_text(str(paste_count))
            pending = pending[end + 6:]
            draw_at = time.monotonic() + (1.0 if kind == "slow" else 0.01)
            if kind == "never-draw":
                draw_at = None
            if kind == "send-exit":
                sys.exit(0)
        while b"\t" in pending and pasted is not None and not draw_at:
            before, pending = pending.split(b"\t", 1)
            tabs += 1
            (log / "tabs").write_text(str(tabs))
            if script.get("exit") == "tab":
                sys.exit(0)
            if "resize" in script:
                subprocess.run(["tmux", "resize-window", "-x", str(script["resize"]), "-y", "50"], check=True)  # nosec B603, B607 - fixed argument list, no shell, in a test fake that resizes its own tmux window
            if "tab" in script:
                scripted("tab")
        while b"\r" in pending:
            before, pending = pending.split(b"\r", 1)
            enters += 1
            paste_enters += 1
            enter_times.append(time.monotonic())
            (log / "enter_times").write_text(json.dumps(enter_times))
            (log / "enters").write_text(str(enters))
            if pasted is None or draw_at or kind in ("never-send", "never-draw", "send-never", "send-busy-draft"):
                continue
            if script:
                if "enter" in script:
                    messages.append(pasted.decode())
                    (log / "messages.json").write_text(json.dumps(messages))
                    scripted("enter")
                continue
            if kind in ("lost", "busy-draft-lost") and enters == 1:
                continue
            if kind == "send-lost" and paste_enters == 1:
                continue
            if kind.startswith("send-change-"):
                if kind == "send-change-approval":
                    messages.append(pasted.decode())
                    (log / "messages.json").write_text(json.dumps(messages))
                    draw(capture("approval"))
                elif kind == "send-change-menu":
                    draw("Codex menu\nPress enter to confirm or esc to cancel\n")
                elif kind == "send-change-count":
                    draw("› [Pasted Content 99999 chars]\n  GPT-6-Luna low · ~/demo/project\n")
                else:
                    draw("› private replacement\n  GPT-6-Luna low · ~/demo/project\n")
                continue
            if kind == "send-no-line":
                draw(capture("ready"))
                continue
            if kind == "send-moving":
                draw((fixtures / "0.174.0/unsent-after-esc-30-lines-52.screen").read_text())
                continue
            if kind == "send-busy-after-enter":
                draw("• Working (1s • esc to interrupt)\n" + wrapped(pasted.decode()) + "\n  GPT-6-Luna low · ~/demo/project\n")
                continue
            if kind == "send-old-notice":
                draw(last_drawing.replace("• old answer", "• old answer\nNotice: changed").replace("GPT-6-Luna low", "GPT-6-Luna medium"))
                continue
            (log / "message").write_bytes(pasted)
            messages.append(pasted.decode())
            (log / "messages.json").write_text(json.dumps(messages))
            if kind == "approval-tricky":
                # Hand-made menu: quoted command text resembles a status, but the final key hint is authoritative.
                draw("› 1. Yes, proceed\n  2. No: command prints demo · /tmp/example\n  Press enter to confirm or esc to cancel\n")
            elif kind == "approval":
                draw(capture("approval"))
            elif kind.startswith("send-"):
                if kind in ("send-scrolled", "send-scrolled-busy"):
                    columns = 52 if os.get_terminal_size(fd).columns <= 52 else 200
                    last_drawing = (fixtures / "0.174.0" / f"done-shortened-{columns}.screen").read_text()
                else:
                    prior = last_drawing.split("› Ask Codex to do anything", 1)[0]
                    last_drawing = prior + wrapped(pasted.decode()) + "\n• answer " + str(len(messages)) + "\n" + empty_composer
                if kind == "send-scrolled-busy":
                    draw("• Working (1s • esc to interrupt)\n" + empty_composer)
                    finish_at = time.monotonic() + 1
                else:
                    draw(last_drawing)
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
