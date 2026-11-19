#!/usr/bin/env bash
# integration-version.sh: `remote-session --version` (and `version`) prints "remote-session X.Y.Z" from the plugin manifest beside bin/, also
# when run through a symlink, needs no host and no ssh, takes no arguments, and exits 5 when the manifest can't be read.
# Runs offline. Usage: tests/integration-version.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
src=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir
want=$(sed -n 's/^ *"version": *"\([^"]*\)".*/\1/p' "$src/.claude-plugin/plugin.json" | head -1)
run() { out=$(env -u REMOTE_SESSION_HOST XDG_CONFIG_HOME=$t/noconf PATH=/usr/bin:/bin "$@" 2>&1); rc=$?; }

echo "== the version comes from the manifest"
run "$src/bin/remote-session" --version
[ "$rc" = 0 ] && [ "$out" = "remote-session $want" ] && ok "--version prints remote-session $want, no host set" || bad "--version: exit $rc: $out"
run "$src/bin/remote-session" version
[ "$rc" = 0 ] && [ "$out" = "remote-session $want" ] && ok "version prints the same" || bad "version: exit $rc: $out"
run "$src/bin/remote-session" --version extra
[ "$rc" = 64 ] && ok "an extra argument is a usage error (64)" || bad "extra argument: exit $rc"

echo "== through links"
mkdir -p "$t/bin" "$t/a/b"
ln -s "$src/bin/remote-session" "$t/bin/rs"
run "$t/bin/rs" --version
[ "$rc" = 0 ] && [ "$out" = "remote-session $want" ] && ok "a symlink to the script finds the manifest" || bad "symlink: exit $rc: $out"
ln -s "$t/bin/rs" "$t/a/b/rs2"; (cd "$t/a/b" && ln -s rs2 rs3)
run "$t/a/b/rs3" --version
[ "$rc" = 0 ] && [ "$out" = "remote-session $want" ] && ok "a chain of links, one of them relative, finds it too" || bad "chain: exit $rc: $out"

echo "== a linked folder"
mkdir -p "$t/plug/real"; cp -R "$src/.claude-plugin" "$t/plug/.claude-plugin"; cp -R "$src/bin" "$t/plug/real/bin"; ln -s real/bin "$t/plug/bin"
mkdir -p "$t/dirlink"; ln -s "$src/bin" "$t/dirlink/bin"
run "$t/dirlink/bin/remote-session" --version
[ "$rc" = 0 ] && [ "$out" = "remote-session $want" ] && ok "a bin/ folder reached through a link finds the plugin's own manifest" || bad "linked folder: exit $rc: $out"

echo "== no manifest"
mkdir -p "$t/copy/bin"; cp "$src/bin/remote-session" "$t/copy/bin/"
run "$t/copy/bin/remote-session" --version
[ "$rc" = 5 ] && grep -q "can't read the version" <<<"$out" && ok "an unreadable manifest exits 5 with a one-line message" || bad "no manifest: exit $rc: $out"

rs_summary
