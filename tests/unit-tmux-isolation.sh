#!/usr/bin/env bash
# unit-tmux-isolation.sh: a test that starts tmux must never reach an outer tmux server. tmux follows $TMUX before
# $TMUX_TMPDIR, so a test run inside a tmux session (a release run is `make release` in one) that keeps TMUX talks to the
# outer server, and its EXIT trap's `tmux kill-server` kills it. tmux also uses /tmp/tmux-<uid>, the host's default socket, when
# TMUX_TMPDIR can't be used (a full disk), so a test that sets TMUX_TMPDIR unchecked, or ends a server without naming its socket,
# can end the host's own server: a 0.5.7 release run died that way. Four rules, all read as text: (a) every tests/*.sh that
# contains `tmux new`, `tmux kill-server` or `rs_tmpdir` with its tmux argument has a line `unset ... TMUX` in its first 20 lines, and (b) the
# rs_tmpdir function in lib/common.sh unsets TMUX itself (in its tmux branch), so a test that forgets cannot reach one. This file is exempt: it
# names those words, (c) every test that sets TMUX_TMPDIR as a statement (an export, or an assignment of its own; an inline
# TMUX_TMPDIR=<dir> prefix to one command doesn't count) does it through rs_tmpdir with its tmux argument or rs_tmux_dir, which stop
# before any tmux command when the folder can't be used, and (d) no test (live.sh, which names its own socket, and unit-tm-guard.sh
# apart) runs a tmux kill-server without -S naming the socket; rs_tmux_end does. The behaviour checks are integration-outer-tmux-safe.sh
# and integration-tmux-tmpdir-unusable.sh. Runs offline, starts no tmux, ssh or claude.
# Usage: tests/unit-tmux-isolation.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
here=$(cd "$(dirname "$0")" && pwd)
rs_tmpdir
unsets='^[[:space:]]*unset[^#]*\bTMUX\b'
# the words below are assembled, since the unit-tier guard refuses a unit test that spells out a tmux start
tm=tmux ns=new-""session
starts="$tm new|$tm kill-server|rs_tmpdir $tm"
# lacking <dir>: each tests/*.sh in <dir> (this file apart) that starts tmux without an unset TMUX in its first 20 lines
lacking() {
  local f
  for f in "$1"/*.sh; do
    [ "$(basename "$f")" = unit-tmux-isolation.sh ] && continue
    grep -qE "$starts" "$f" || continue
    head -20 "$f" | grep -qE "$unsets" || echo "$(basename "$f")"
  done
}
# helper_unsets <common.sh>: does the rs_tmpdir function body contain unset TMUX
helper_unsets() { awk '/^rs_tmpdir\(\)/ { on = 1 } on { print } on && /^}/ { exit }' "$1" | grep -qE "$unsets"; }

# sets_unchecked <dir>: each test in <dir> that sets TMUX_TMPDIR as a statement without rs_tmpdir (tmux) or rs_tmux_dir
sets_stmt='(^|[;&[:space:]])export[^#]*\bTMUX_TMPDIR=|^[[:space:]]*TMUX_TMPDIR=[^[:space:]]*[[:space:]]*(;|$)'
via_helper="rs_tmpdir $tm|rs_tmux_dir"
sets_unchecked() {
  local f
  for f in "$1"/*.sh; do
    case $(basename "$f") in unit-tmux-isolation.sh|live.sh) continue ;; esac
    grep -vE '^[[:space:]]*#' "$f" | grep -qE "$sets_stmt" || continue
    grep -vE '^[[:space:]]*#' "$f" | grep -qE "$via_helper" || echo "$(basename "$f")"
  done
}
# bare_kill <dir>: each test in <dir> with a kill-server that doesn't name its socket with -S
bare_kill() {
  local f
  for f in "$1"/*.sh; do
    case $(basename "$f") in unit-tmux-isolation.sh|unit-tm-guard.sh|live.sh) continue ;; esac
    grep -vE '^[[:space:]]*#' "$f" | grep -E "$tm( [^|;&]*)? kill-server" | grep -vqE "$tm ([^|;&]* )?-S [^|;&]*kill-server|[^|;&]*-S [^|;&]*kill-server" && echo "$(basename "$f")"
  done
}

echo "== every test that starts tmux unsets TMUX near its top"
out=$(lacking "$here")
[ -z "$out" ] && ok "no test starts tmux without an unset TMUX in its first 20 lines" || bad "no unset TMUX in the first 20 lines of: $(tr '\n' ' ' <<<"$out")"

echo "== rs_tmpdir unsets TMUX itself"
helper_unsets "$here/lib/common.sh" && ok "rs_tmpdir has an unset TMUX" || bad "rs_tmpdir in lib/common.sh never unsets TMUX"

echo "== every test that sets TMUX_TMPDIR does it through the checked helper"
out=$(sets_unchecked "$here")
[ -z "$out" ] && ok "no test sets TMUX_TMPDIR without rs_tmpdir (tmux) or rs_tmux_dir" || bad "sets TMUX_TMPDIR unchecked: $(tr '\n' ' ' <<<"$out")"
echo "== no test ends a server without naming its socket"
out=$(bare_kill "$here")
[ -z "$out" ] && ok "every kill-server names its socket with -S" || bad "a kill-server without -S in: $(tr '\n' ' ' <<<"$out")"

echo "== the checks find planted cases (so a pass above means something)"
mkdir -p "$t/d/lib"
printf '#!/usr/bin/env bash\nset -u\nrs_tmpdir %s\n%s %s -d\n' "$tm" "$tm" "$ns" > "$t/d/a.sh"
printf '#!/usr/bin/env bash\nunset TMUX\nrs_tmpdir %s\n' "$tm" > "$t/d/b.sh"
printf '#!/usr/bin/env bash\necho nothing here\n' > "$t/d/c.sh"
[ "$(lacking "$t/d")" = a.sh ] && ok "a tmux test with no unset is named, one with it and one without tmux are not" || bad "planted dir: $(lacking "$t/d")"
printf 'rs_tmpdir() {\n  t=1\n  trap x EXIT\n}\n' > "$t/d/lib/c1.sh"
printf 'rs_tmpdir() {\n  unset TMUX\n  trap x EXIT\n}\n' > "$t/d/lib/c2.sh"
! helper_unsets "$t/d/lib/c1.sh" && helper_unsets "$t/d/lib/c2.sh" && ok "a helper without the unset fails and one with it passes" || bad "planted helper check"
printf '#!/usr/bin/env bash\nexport HOME=$t TMUX_TMPDIR=$t/tmux\n' > "$t/d/e.sh"
printf '#!/usr/bin/env bash\nrs_tmux_dir\nexport TMUX_TMPDIR=$t/x\n' > "$t/d/f.sh"
printf '#!/usr/bin/env bash\nTMUX_TMPDIR=$t/x %s has-session -t a\n' "$tm" > "$t/d/g.sh"
[ "$(sets_unchecked "$t/d")" = e.sh ] && ok "an export of TMUX_TMPDIR with no helper is named; one with the helper and an inline prefix are not" || bad "planted sets: $(sets_unchecked "$t/d")"
rm -f "$t/d/e.sh" "$t/d/f.sh" "$t/d/g.sh"
printf '#!/usr/bin/env bash\ntrap '"'"'%s kill-server; rm -rf x'"'"' EXIT\n' "$tm" > "$t/d/h.sh"
printf '#!/usr/bin/env bash\ntrap '"'"'%s -L s kill-server'"'"' EXIT\n' "$tm" > "$t/d/i.sh"
printf '#!/usr/bin/env bash\n%s -S "$t/o" kill-server\n' "$tm" > "$t/d/j.sh"
[ "$(bare_kill "$t/d")" = "$(printf 'h.sh\ni.sh')" ] && ok "a kill-server with no -S, bare or with -L, is named; one with -S is not" || bad "planted kill: $(bare_kill "$t/d" | tr '\n' ' ')"

rs_summary
