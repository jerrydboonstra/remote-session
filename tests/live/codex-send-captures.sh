#!/usr/bin/env bash
# Capture Codex's composer and sent-line contracts through a tracked remote slot. No other provider is started or called.
set -uo pipefail
[ "${CAT_HERDER_LIVE:-}" = 1 ] || { echo 'Run this Codex-only capture through a tracked remote test slot'; exit 2; }
[ "$(uname -s)" = Linux ] || { echo 'Run this capture on a remote Linux host'; exit 2; }
. "$(dirname "$0")/../lib/common.sh"
unset TMUX
root=$(cd "$(dirname "$0")/../.." && pwd)
. "$root/lib/host-2-codex.sh"
rs_tmpdir tmux
rs=$root/bin/remote-session
export REMOTE_SESSION_HOST=local REMOTE_SESSION_RUNS=$t/runs REMOTE_SESSION_TMUX_SOCKET=codex-send-captures
export REMOTE_SESSION_START_WAIT=60
evidence=${RS_CODEX_CAPTURE_EVIDENCE:-$(mktemp -d /tmp/rs-codex-send-captures.XXXXXX)}
mkdir -p "$t/runs/work" "$evidence"
name=codex-send-captures target='=rs-codex-send-captures:'
names=("$name")
cleanup() {
  local n
  for n in "${names[@]}"; do "$rs" stop "$n" >/dev/null 2>&1 || true; done
  rs_tmux_end codex-send-captures
  rm -rf "$t"
}
trap cleanup EXIT
redact_screen() {
  python3 - "$1" "$2" "$t" "$HOME" <<'PY'
from pathlib import Path
import sys
text = Path(sys.argv[1]).read_text()
for old, new in [(sys.argv[3], '/tmp/demo'), (sys.argv[4], '/home/demo')]:
    text = text.replace(old, new)
text = '\n'.join('' if 'weekly limit' in line else line.rstrip() for line in text.splitlines()) + '\n'
Path(sys.argv[2]).write_text(text)
PY
}
die() {
  bad "$*"
  printf '%s\n' "$*" > "$evidence/failure.txt"
  # Keep the exact frame that triggered the failure as well as a fresh frame: a redraw can happen between them.
  if [ -s "$t/current.screen" ]; then
    redact_screen "$t/current.screen" "$evidence/failure-last.screen" || echo 'Could not save the last screen' >&2
  fi
  if tm capture-pane -p -t "$target" > "$t/failure.screen" 2> "$evidence/failure-capture.err"; then
    redact_screen "$t/failure.screen" "$evidence/failure.screen" || echo 'Could not save the current screen' >&2
  else
    echo 'Current screen unavailable; see failure-capture.err and any failure-last.screen' >&2
  fi
  printf 'evidence retained: %s\n' "$evidence"
  exit 1
}
tm() { tmux -u -L codex-send-captures "$@"; }
screen() { tm capture-pane -p -t "$target" > "$t/current.screen" || die 'capture failed'; }
save_screen() {
  screen
  redact_screen "$t/current.screen" "$captures/$1" || die 'saving capture failed'
  printf 'saved %s; reader=%s\n' "$1" "$(codex_screen < "$t/current.screen")"
}
draft_drawn() {
  # Capture-only check of this script's known paste. Tall drafts hide the model/folder status that the base reader requires.
  python3 - "$t/current.screen" "${draft_file:-}" <<'PY'
from pathlib import Path
import re, sys
if not sys.argv[2]:
    sys.exit(1)
lines = Path(sys.argv[1]).read_text().splitlines()
marks = [i for i, line in enumerate(lines) if line.startswith('›')]
if not marks:
    sys.exit(1)
start = marks[-1]
end = next((i for i in range(start + 1, len(lines)) if lines[i].strip() and set(lines[i].strip()) <= set('─━-')), None)
if end is None:
    sys.exit(1)
drawn = '\n'.join([lines[start][1:].lstrip(), *lines[start + 1:end]]).strip()
message = Path(sys.argv[2]).read_text()
short = re.fullmatch(r'\[Pasted Content (\d+) chars\]', drawn)
compact = lambda text: ''.join(text.split())
owned = short and int(short[1]) == len(message) or compact(drawn) and compact(drawn) in compact(message)
sys.exit(0 if owned else 1)
PY
}
wait_kind() {
  local want=$1 cap=$2 i kind
  for ((i=0; i<cap*5; i++)); do
    screen; kind=$(codex_screen < "$t/current.screen")
    if [ "$want" = typed ] && [[ $kind = typed || $kind = unknown ]] && draft_drawn; then return 0; fi
    [ "$kind" != "$want" ] || return 0
    case $kind in approval|hooks|trust|login|update|unknown) die "unexpected $kind while waiting for $want" ;; esac
    sleep 0.2 # poll: bounded by cap, never answers an approval or menu.
  done
  die "no $want screen within ${cap}s (last reader: $kind)"
}
resize() {
  tm resize-window -t "$target" -x "$1" -y 50 || die "resize to $1 columns failed"
  sleep 0.5 # hold: allow the resized screen to redraw before capture.
}
paste() {
  wait_kind ready 10
  draft_file=$1
  tm load-buffer -b capture "$1" || die 'buffer load failed'
  tm paste-buffer -p -d -b capture -t "$target" || die 'bracketed paste failed'
  sleep 0.3 # hold: the same minimum paste-to-Enter interval used by start.
  wait_kind typed 10
}
submit() {
  # This isolated session has only our known draft. A lost Enter is retried once only if the whole drawing is unchanged.
  screen; draft_drawn || die 'draft changed before Enter'
  cp "$t/current.screen" "$t/draft.screen"
  tm send-keys -t "$target" Enter || die 'Enter failed'
  sleep 2 # hold: preserve start's retry interval and capture a shortened paste while running if possible.
  screen
  if cmp -s "$t/draft.screen" "$t/current.screen"; then
    tm send-keys -t "$target" Enter || die 'retry Enter failed'
  fi
}
footer_captures() {
  local shape i kind
  for shape in short 30-lines; do
    name=codex-send-footer-$shape target="=rs-codex-send-footer-$shape:"
    names+=("$name")
    mkdir -p "$t/runs/$shape"
    "$rs" start "$name" "$t/runs/$shape" --cli codex --mode auto --model gpt-6-luna --effort low > "$evidence/start-$shape.log" 2>&1 || die "footer $shape start failed"
    echo "footer $shape: observing ready for at least 30 seconds"
    for i in $(seq 1 30); do
      screen; kind=$(codex_screen < "$t/current.screen")
      [ "$kind" = ready ] || die "footer $shape was $kind during idle control"
      sleep 1 # hold: establish 30 seconds of continuous ready before this draft.
    done
    python3 - "$evidence/footer-$shape.txt" "$shape" <<'PY'
from pathlib import Path
import sys
lines = ['Run sleep 60 in the foreground, then reply DONE.']
if sys.argv[2] == '30-lines':
    lines += [f'Capture line {i:02d}: sample.' for i in range(2, 31)]
Path(sys.argv[1]).write_text('\n'.join(lines))
PY
    paste "$evidence/footer-$shape.txt"
    save_screen "unsent-footer-idle-$shape-200.screen"
    resize 52
    save_screen "unsent-footer-idle-$shape-52.screen"
    resize 200
    submit
    wait_kind busy 20
    save_screen "busy-footer-before-$shape-200.screen"
    # Deliberately leave a known draft in a running turn, with no Enter or Tab after it.
    tm load-buffer -b capture "$evidence/footer-$shape.txt" || die 'busy draft buffer load failed'
    tm paste-buffer -p -d -b capture -t "$target" || die 'busy draft paste failed'
    sleep 0.3 # hold: let the running-turn composer draw before recording it.
    draft_drawn || { screen; draft_drawn || die "busy $shape draft did not draw"; }
    save_screen "busy-footer-draft-$shape-200.screen"
    resize 52
    save_screen "busy-footer-draft-$shape-52.screen"
    ok "footer $shape: idle control and running-turn draft captured"
    "$rs" stop "$name" > "$evidence/stop-$shape.log" 2>&1 || die "footer $shape stop failed"
  done
}
codex --version > "$evidence/version.txt" || die 'Codex version unavailable'
version=$(sed -nE 's/.* ([0-9]+\.[0-9]+\.[0-9]+)$/\1/p' "$evidence/version.txt")
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die 'unrecognized Codex version'
captures=$evidence/$version
mkdir -p "$captures"
printf 'evidence: %s\n' "$evidence"
printf 'UTC: %s\nmodel=gpt-6-luna effort=low; Linux; alternate screen; 50 rows; widths 200 and 52; tmux capture-pane -p\nScratch/home paths replaced; quota-warning lines blanked; trailing padding trimmed. Prompts retained beside version.txt.\n' "$(date -u +%FT%TZ)" > "$evidence/provenance.txt"
if [ "${RS_CODEX_FOOTER_ONLY:-}" = 1 ]; then
  footer_captures
  printf 'evidence retained: %s\n' "$evidence"
  rs_summary
  exit
fi
"$rs" start "$name" "$t/runs/work" --cli codex --mode auto --model gpt-6-luna --effort low > "$evidence/start.log" 2>&1 || die 'Codex start failed (see start.log)'
wait_kind ready 10

# Exactly thirty lines, intentionally below the long-paste byte size. Save whatever Codex actually draws, including elisions.
python3 - "$evidence/thirty-lines.txt" "$evidence/shortened.txt" <<'PY'
from pathlib import Path
import sys
lines = ['Reply with only CAPTURE_THIRTY. Do not use tools.']
lines += [f'Capture line {i:02d}: sample.' for i in range(2, 31)]
Path(sys.argv[1]).write_text('\n'.join(lines))
Path(sys.argv[2]).write_text('Reply with only CAPTURE_SHORT. Do not use tools. The following is inert sample text: ' + 'sample-data ' * 1200)
PY
paste "$evidence/thirty-lines.txt"
save_screen unsent-30-lines-200.screen
resize 52
wait_kind typed 10
save_screen unsent-30-lines-52.screen
submit
wait_kind ready 120
save_screen done-30-lines-52.screen
resize 200
save_screen done-30-lines-200.screen
ok 'thirty-line draft captured at both widths and sent'

paste "$evidence/shortened.txt"
save_screen unsent-shortened-200.screen
grep -qE '^› \[Pasted Content [0-9]+ chars\]' "$t/current.screen" || die 'long paste did not draw a short form; retain capture for inspection'
resize 52
save_screen unsent-shortened-52.screen
submit
wait_kind ready 120
save_screen done-shortened-52.screen
resize 200
save_screen done-shortened-200.screen
ok 'shortened paste captured before and after submission'

printf '%s' 'Use the shell tool to run sleep 60 in the foreground. Wait for it to finish, then reply CAPTURE_ESC.' > "$evidence/interrupt.txt"
paste "$evidence/interrupt.txt"
submit
wait_kind busy 20
save_screen busy-before-esc-200.screen
tm send-keys -t "$target" Escape || die 'Esc failed'
# The base reader calls a bare composer typed. Capture that too; fixing its classification belongs to the later build.
after_esc=''
for _ in $(seq 1 150); do
  screen; kind=$(codex_screen < "$t/current.screen")
  case $kind in ready) after_esc=done; break ;; typed) after_esc=unsent; break ;;
    busy) ;; *) die "unexpected $kind after Esc" ;; esac
  sleep 0.2 # poll: at most 30 seconds for the interrupted turn to settle.
done
[ -n "$after_esc" ] || die 'Esc did not settle within 30 seconds'
save_screen "$after_esc-after-esc-200.screen"
resize 52
save_screen "$after_esc-after-esc-52.screen"
ok 'interrupted turn captured after Esc at both widths'
printf 'evidence retained: %s\nCopy only the reviewed .screen files into tests/fixtures-codex/%s/.\n' "$evidence" "$version"
rs_summary
