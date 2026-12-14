#!/usr/bin/env bash
# The real typing-lock functions with controlled mkdir interleavings, no tmux, ssh or provider calls; bash 3.2 compatible.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
root=$(cd "$(dirname "$0")/.." && pwd)
. "$root/lib/host-2-screen.sh"
rs_tmpdir
STATE=$t/state S=rs-demo; mkdir -p "$STATE/typing"
type_key() { printf demo; }
fail() { echo "remote-session: $*" >&2; exit 5; }
start_left() { :; }

for scenario in released held same-kind probe-fails; do
  rm -rf "$STATE/typing/demo"; mkdir "$STATE/typing/demo"
  printf '%s\n' 'send another-owner' > "$STATE/typing/demo/owner"
  : > "$t/probes"; : > "$t/sleeps"
  out=$( (
    TLOCK= TTOKEN= SECONDS=0
    mkdir() {
      if [ "$1" = "$STATE/typing/demo" ] && [ ! -e "$t/first-$scenario" ]; then
        : > "$t/first-$scenario"
        if [ "$scenario" = released ]; then command rmdir "$STATE/typing/demo" 2>/dev/null || { rm "$STATE/typing/demo/owner"; command rmdir "$STATE/typing/demo"; }; fi
        return 1
      fi
      if [ "$1" != -p ] && [ "$1" != "$STATE/typing/demo" ]; then
        printf '%s\n' "$1" >> "$t/probes"
        [ "$scenario" != probe-fails ] || { printf 'mkdir: %s: Permission denied\n' "$1" >&2; return 1; }
      fi
      command mkdir "$@"
    }
    python3() {
      if [ "$1" = -I ] && [ "${2:-}" = - ] && [[ ${3:-} == "$STATE/typing/"* ]]; then
        printf '%s\n' "$3" >> "$t/probes"
        [ "$scenario" != probe-fails ] || { printf 'Permission denied\n'; return 1; }
      fi
      command python3 "$@"
    }
    # Advancing the shell clock tests the 30-second deadline without a real wait.
    sleep() { printf 'wait\n' >> "$t/sleeps"; SECONDS=31; }
    if [ "$scenario" = same-kind ]; then type_lock send skip || busy_typing
    else type_lock send || busy_typing; fi
    echo acquired
    type_unlock
  ) 2>&1); rc=$?
  probes=$(wc -l < "$t/probes" | tr -d ' ')
  [ "$probes" = 1 ] && ok "$scenario: one independent parent writability probe" || bad "$scenario: expected one probe, got $probes"
  case $scenario in
    released) [ "$rc" = 0 ] && [ "$out" = acquired ] && [ ! -d "$STATE/typing/demo" ] && ok 'lock released after failed mkdir is acquired and unlocked' || bad "released: exit $rc: $out" ;;
    held) [ "$rc" = 1 ] && [ -s "$t/sleeps" ] && [ -f "$STATE/typing/demo/owner" ] && [[ $out == *'skipped (another remote-session is typing into it)'* ]] && ok 'held lock keeps its wait, message, exit 1 and owner' || bad "held: exit $rc: $out" ;;
    same-kind) [ "$rc" = 1 ] && [ ! -s "$t/sleeps" ] && [ -f "$STATE/typing/demo/owner" ] && ok 'same-kind skip leaves the held lock alone' || bad "same-kind: exit $rc: $out" ;;
    probe-fails)
      [ "$rc" = 5 ] && [[ $out == "remote-session: can't write to $STATE/typing: Permission denied; run this outside the sandbox, or let it write there" ]] && ok 'probe failure: exit 5 with only the system reason' || bad "probe failure: exit $rc: $out"
      [ ! -s "$t/sleeps" ] && ok 'probe failure: no sleep' || bad 'probe failure slept' ;;
  esac
  left=0; for d in "$STATE/typing"/* "$STATE/typing"/.[!.]*; do [ ! -d "$d" ] || left=$((left + 1)); done
  expected=1; [ "$scenario" != released ] || expected=0
  [ "$left" = "$expected" ] && ok "$scenario: no probe folder left" || bad "$scenario: a probe folder was left"
done
rs_summary
