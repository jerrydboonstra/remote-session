#!/usr/bin/env bash
# unit-reply-clean.sh: the only way `reply` prints a session's words is through clean_reply (control characters dropped), so a
# change that prints the host's answer some other way is red. Reads files only. Usage: tests/unit-reply-clean.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
here=$(cd "$(dirname "$0")/.." && pwd)
br=$(awk '/^  reply\)/ {on=1; print; next} on && /^  [a-z|*-]+\)/ {exit} on {print}' "$here/lib/caller-2-commands.sh")
[ -n "$br" ] && ok "found the caller's reply branch" || bad "no reply) branch in lib/caller-2-commands.sh"
grep -q 'clean_reply' <<<"$br" && ok "the branch takes the text through clean_reply" || bad "the reply branch does not use clean_reply"
! grep -E '(echo|printf)[^|]*\$\{?out' <<<"$br" | grep -vE '>&2|head1|sed -n 2p' | grep -q . && ok "and prints no raw host answer to stdout" || bad "the branch prints the host's answer raw: $(grep -E '(echo|printf)[^|]*\$\{?out' <<<"$br" | head -2)"
[ "$(grep -c 'rs-reply:' "$here"/lib/*.sh | awk -F: '{s+=$2} END {print s}')" -ge 2 ] && ok "the host's rs-reply line is written and read" || bad "rs-reply line not found on both sides"
rs_summary
