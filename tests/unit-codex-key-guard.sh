#!/usr/bin/env bash
# Only codex_type (under the typing lock) and the launch in codex_start send Enter or Tab to a Codex pane: codex_wait
# answers startup screens with its fixed keys, and no other function of the Codex file may press either. Reads files only.
set -uo pipefail
# shellcheck disable=SC1091
. "$(dirname "$0")/lib/common.sh"
root=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir
keys() { # <file>: each function with a send-keys line other than codex_wait's two fixed keys (a key in a variable counts)
  awk '/^[a-z_]+\(\)/ { name=$1; sub(/\(\).*/, "", name) }
    /send-keys/ && !/(-l 3;|Escape;)/ { print name }' "$1" | sort -u
}
# shellcheck disable=SC2016,SC2154  # the fixture's $key is text; rs_tmpdir sets t
printf '%s\n' 'codex_type() {' '  tm send-keys -t x Tab' '}' 'codex_stray() {' '  tm send-keys -t x "$key"' '}' > "$t/fixture"
# shellcheck disable=SC2154
got=$(keys "$t/fixture" | tr '\n' ' ')
if [ "$got" = 'codex_stray codex_type ' ]; then ok 'a stray sender is seen'; else bad "fixture: $got"; fi
got=$(keys "$root/lib/host-2-codex.sh" | tr '\n' ' ')
if [ "$got" = 'codex_start codex_type ' ]; then ok 'only codex_type and the launch send a key that can submit'; else bad "senders of a key: $got"; fi
rs_summary
