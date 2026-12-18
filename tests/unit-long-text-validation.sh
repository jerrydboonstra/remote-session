#!/usr/bin/env bash
# Guard whole-prompt whitespace deletion and check each validation seam without starting a session.
# Run with --speed to time the same seams on stock Bash 3.2, one process per check.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
root=$(cd "$(dirname "$0")/.." && pwd)

validate() (
  local check=$1 text=$2
  . "$root/lib/caller-1-helpers.sh"
  . "$root/lib/host-2-screen.sh"
  . "$root/lib/host-2-codex.sh"
  die() { printf 'remote-session: %s\n' "$*" >&2; exit 64; }
  fail() { printf 'remote-session: %s\n' "$*" >&2; exit 5; }
  remote() { echo 'reached transport'; exit 42; }
  type_lock() { echo 'reached typing lock'; exit 42; }
  case $check in
    plain_text) plain_text "$text" 'the prompt' ;;
    codex_start)
      local SOCK='' ALSO='' DEFAULT_MODEL='' HOST=offline RS_ROOT=$root cmd=start
      local REMOTE_SESSION_START_WAIT=180
      set -- demo workspace --cli codex --mode auto "$text"
      . "$root/lib/caller-2-commands.sh" ;;
    paste_safe) paste_safe "$text" 'the prompt' ;;
    codex_send) codex_send demo "$text" ;;
    codex_approval_safe) codex_approval_safe "$text" ;;
    *) exit 2 ;;
  esac
)

case ${1:-} in
  --check)
    printf 'Bash %s\n' "$BASH_VERSION"
    IFS= read -r -d '' text || true
    validate "$2" "$text"
    exit $? ;;
  --speed)
    exec python3 -I - "${BASH_SOURCE[0]}" <<'PY'
import os
import signal
import subprocess
import sys
import time

bash = "/bin/bash"
version = subprocess.check_output([bash, "-c", 'printf "%s" "$BASH_VERSION"'], text=True)
if not version.startswith("3.2."):
    print(f"SKIP: {bash} is {version}; this timing check requires Bash 3.2")
    sys.exit(2)

line = b"0123456789abcdef" * 4
text = (line + b"\n") * 1100
print(f"Input: 1,100 lines, 64 characters per line, {len(text)} bytes including newlines", flush=True)
failed = False
for check, expected in (
    ("plain_text", 0), ("codex_start", 42), ("paste_safe", 0),
    ("codex_send", 42), ("codex_approval_safe", 0),
):
    start = time.monotonic()
    with subprocess.Popen(
        [bash, sys.argv[1], "--check", check], stdin=subprocess.PIPE,
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, start_new_session=True,
    ) as process:
        try:
            output, _ = process.communicate(text, timeout=10)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            output, _ = process.communicate()
            print(f"FAIL {check}: stopped after 10 seconds\n{output.decode(errors='replace').strip()}", flush=True)
            failed = True
            continue
    elapsed = time.monotonic() - start
    ok = process.returncode == expected and elapsed <= 5
    print(f"{'ok' if ok else 'FAIL'} {check}: {elapsed:.3f} s, exit {process.returncode} (expected {expected})", flush=True)
    print(output.decode(errors="replace").strip(), flush=True)
    failed |= not ok
sys.exit(int(failed))
PY
    ;;
esac

# Report one source line for each global deletion of whitespace using a Bash expansion.
# Ignore comments, prefix trimming, and substitutions that replace bytes instead of deleting them.
# Keep the Python heredoc outside the command substitution for Bash 3.2's parser.
whitespace_sites() (
  cd "$root" && python3 -I - <<'PY'
import re
from pathlib import Path

shell_tokens = re.compile(r"""\\.|'[^']*'|"(?:\\.|[^"\\])*"|(?<![^\s;|&()])#.*$""")
deletes_whitespace = re.compile(r"\$\{(?:[a-zA-Z_][a-zA-Z0-9_]*|[0-9]+)//(?:\[\[:space:\]\]|\$'(?:\\[ntrvf])+')/?\}")
for path in sorted(Path("lib").glob("*.sh")):
    for number, line in enumerate(path.read_text().split("\n"), 1):
        code = shell_tokens.sub(lambda token: "" if token[0].startswith("#") else token[0], line)
        if deletes_whitespace.search(code):
            print(f"{path}:{number}: {code.strip()}")
PY
)
sites=$(whitespace_sites) || bad "could not inspect prompt whitespace substitutions"
if [ -n "$sites" ]; then
  while IFS= read -r site; do bad "$site"; done <<<"$sites"
else
  ok 'no whole-prompt whitespace deletion uses Bash substitutions'
fi

# A byte-oriented tr, such as GNU tr, can leave UTF-8 whitespace that Bash recognizes.
utf8=$(locale -a | awk 'tolower($0) ~ /utf-?8/ { print; exit }')
em_space=$'\xe2\x80\x83'
if [ -n "$utf8" ] && (export LC_ALL=$utf8; [[ $em_space == [[:space:]] ]]); then
  check_unicode_approval() (
    export LC_ALL=$utf8
    tr() { LC_ALL=C command tr "$@"; }
    validate codex_approval_safe "$1"
  )
  status=0
  check_unicode_approval "Press${em_space}enter to confirm or esc to cancel" || status=$?
  [ "$status" = 1 ] && ok 'Unicode whitespace in the hint cannot confirm approval' || bad "Unicode hint: wanted exit 1, got $status"
  check_unicode_approval "ordinary${em_space}text" \
    && ok 'Unicode whitespace in ordinary text can still allow confirmation' || bad 'ordinary Unicode text rejected approval'
else
  echo 'SKIP: no UTF-8 locale where Bash recognizes the em space'
fi

# Simulate a broken filter independently at each seam, including the host paths that a caller would mask.
tr() { return 1; }
refuses() {
  local check=$1 expected=$2 status=0 output
  output=$(validate "$check" 'plain text' 2>&1) || status=$?
  [ "$status" = "$expected" ] && [[ $output == *'could not be checked'* ]] \
    && ok "$check refuses a failed tr" || bad "$check: wanted exit $expected and a check failure, got $status: $output"
}
refuses plain_text 64
refuses codex_start 64
refuses paste_safe 5
refuses codex_send 5
status=0; validate codex_approval_safe 'plain text' || status=$?
[ "$status" = 1 ] && ok 'a failed tr cannot confirm approval' || bad "codex_approval_safe: wanted exit 1, got $status"
rs_summary
