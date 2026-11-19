#!/usr/bin/env bash
# integration-tmux-tmpdir-unusable.sh: a test whose TMUX_TMPDIR can't be made stops with an error before it runs any tmux
# command, and never ends a server it did not start. tmux uses /tmp/tmux-<uid> (the default socket) when TMUX_TMPDIR can't be
# used, so a bare `tmux kill-server` in a test's EXIT trap then ends the default server: on 2026-11-14 a 0.5.7 release run,
# run in a tmux session on a Mac whose disk was full, died that way with no tag. Here a real outer server on a private socket
# stands in for a release run's session, and a fake tmux on PATH logs every call the test makes, so the test can say that no
# tmux command ran. (The fallback server itself is the host's default one, which a test must never touch, so the log is the
# proof; the real outer server shows the test left other servers alone.)
# The cases: rs_tmpdir tmux on a temp dir that can't hold a folder (stops, exit 2, no tmux call at all, outer server alive); the
# EXIT trap when TMUX_TMPDIR is an unusable path under t (no kill-server without -S naming a socket under t); and the usable case
# (the trap ends the test's own server, by -S). Runs offline, on Linux or a Mac, never as root (a read-only folder still takes a
# mkdir there: that case exits 2 as a skip). Usage: tests/integration-tmux-tmpdir-unusable.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway outer server this test runs in (apt install tmux, or brew install tmux)"; exit 2; }
here=$(cd "$(dirname "$0")" && pwd)
rs_tmpdir
real=$(command -v tmux)
unset TMUX
trap 'chmod -R u+rwx "$t" 2>/dev/null; for s in "$t/outer" $(find "$t" -type s -name default 2>/dev/null); do "$real" -S "$s" kill-server 2>/dev/null; done; rm -rf "$t"' EXIT
mkdir -p "$t/fakebin"
printf '#!/bin/sh\necho "$*" >> "$RS_TMUX_LOG"\nexit 0\n' > "$t/fakebin/tmux"; chmod +x "$t/fakebin/tmux"

"$real" -S "$t/outer" new-session -d -s outer -x 80 -y 20 "exec sleep 600"
pid=$("$real" -S "$t/outer" display-message -p -t outer '#{pid}')
[ -n "$pid" ] && ok "the outer server is up" || bad "the outer server did not start"

# child <name> <script>: runs the script in a fresh bash that has sourced common.sh, with the fake tmux first on PATH and TMUX
# pointing at the outer server, as in a release run's session; leaves its exit status in rc and its calls in $t/<name>.log
child() {
  RS_TMUX_LOG=$t/$1.log RS_REAL_TMUX=$real PATH=$t/fakebin:$PATH TMUX="$t/outer,$pid,0" TMPDIR=$t/tmp.$1 \
    bash -c ". '$here/lib/common.sh'; $2" > "$t/$1.out" 2>&1
  rc=$?
}
for n in a b c d; do mkdir -p "$t/tmp.$n"; : > "$t/$n.log"; done

echo "== a TMUX_TMPDIR that can't be made: an error and exit 2 before any tmux command, and the outer server lives"
# the temp dir is made read-only after mktemp, so the mkdir of t/tmux fails as it does on a full disk
child a 'rs_tmpdir; trap "rs_tmux_end; chmod -R u+rwx \"$t\"; rm -rf \"$t\"" EXIT; chmod 555 "$t"; [ ! -w "$t" ] || { echo RS_SKIP; exit 9; }; rs_tmux_dir; echo "went on past rs_tmux_dir"'
if grep -q RS_SKIP "$t/a.out"; then echo "skip: a read-only folder is still writable here (running as root?)"; exit 2; fi
[ "$rc" = 2 ] && ok "the test stopped with exit 2" || bad "exit $rc (want 2): $(tr '\n' '|' < "$t/a.out")"
grep -q "TMUX_TMPDIR" "$t/a.out" && ! grep -q "went on past" "$t/a.out" && ok "it said so and went no further" || bad "output: $(tr '\n' '|' < "$t/a.out")"
[ ! -s "$t/a.log" ] && ok "no tmux command ran, the exit trap's included" || bad "tmux was called: $(tr '\n' '|' < "$t/a.log")"
"$real" -S "$t/outer" has-session -t outer 2>/dev/null && ok "the outer server is still alive" || bad "the outer server is gone"

echo "== TMUX_TMPDIR an unusable path under t, then exit: no kill-server without -S naming a socket under t"
child b 'rs_tmpdir tmux; export TMUX_TMPDIR=$t/not-made; true'
[ ! -s "$t/b.log" ] && ok "no tmux command ran" || bad "tmux was called: $(tr '\n' '|' < "$t/b.log")"
child d 'rs_tmpdir tmux; export TMUX_TMPDIR=; true'
[ ! -s "$t/d.log" ] && ok "an empty TMUX_TMPDIR: no tmux command ran" || bad "tmux was called: $(tr '\n' '|' < "$t/d.log")"

echo "== a usable TMUX_TMPDIR: set under t, and the exit trap ends the test's own server by its socket"
child c 'rs_tmpdir tmux; "$RS_REAL_TMUX" -f /dev/null new-session -d -s inner "sleep 60"; echo "TMUX_TMPDIR=${TMUX_TMPDIR#"$t"}"'
[ "$rc" = 0 ] && grep -qx 'TMUX_TMPDIR=/tmux' "$t/c.out" && ok "rs_tmpdir tmux made t/tmux and exported it" || bad "exit $rc: $(tr '\n' '|' < "$t/c.out")"
grep -qE '^-S .*/tmux/tmux-[0-9]+/default kill-server$' "$t/c.log" && ok "the trap ended the test's own server by -S" || bad "no -S kill-server in: $(tr '\n' '|' < "$t/c.log")"
! grep -qE '^kill-server' "$t/c.log" && ok "and never a bare kill-server" || bad "a bare kill-server: $(tr '\n' '|' < "$t/c.log")"
"$real" -S "$t/outer" has-session -t outer 2>/dev/null && ok "and the outer server is alive" || bad "the outer server is gone"

rs_summary
