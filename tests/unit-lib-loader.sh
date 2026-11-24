#!/usr/bin/env bash
# unit-lib-loader.sh: bin/remote-session finds the plugin's own lib/ by resolving its real path, and sources lib/caller-*.sh in name
# order (the helpers, then the command branches, which end in exit) after --version, --help and capabilities are answered and the no-host check has passed. It finds lib/ through a linked
# file, a linked bin/ folder, and a ~/.local/bin-style link into a temp installPath. With lib/ missing, --version, --help and
# capabilities still work and any other command prints one line naming the folder and exits 5. A lib/ with no caller-*.sh exits 5 too. The probe files print a marker on stderr when sourced; the command run is an unknown one,
# which the entry refuses with a usage error (64) after the loader, so no tmux, ssh or claude is reached.
# Runs offline, starts no tmux, ssh or claude. Usage: tests/unit-lib-loader.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
src=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir
want=$(sed -n 's/^ *"version": *"\([^"]*\)".*/\1/p' "$src/.claude-plugin/plugin.json" | head -1)
run() { out=$(env XDG_CONFIG_HOME=$t/noconf REMOTE_SESSION_HOST=local PATH=/usr/bin:/bin "$@" 2>&1); rc=$?; }

# a temp installPath: the plugin's bin/, manifest and lib/, with two probes whose names fix the order they are sourced in
inst=$t/inst
mkdir -p "$inst/lib"; cp -R "$src/bin" "$inst/bin"; cp -R "$src/.claude-plugin" "$inst/.claude-plugin"
[ -f "$src/lib/README.md" ] && cp "$src/lib/README.md" "$inst/lib/README.md"
cp "$src"/lib/caller-*.sh "$src"/lib/host-*.sh "$inst/lib/"   # the real parts: the probes run beside them, and an unknown command ends in the real usage error
printf '%s\n' 'echo "PROBE-0 sourced" >&2' > "$inst/lib/caller-0-probe.sh"
printf '%s\n' 'echo "PROBE-1 sourced" >&2' > "$inst/lib/caller-1-probe.sh"
printf '%s\n' 'echo "NOT-A-CALLER sourced" >&2' > "$inst/lib/host-0-probe.sh"

echo "== the real tree has its lib/"
[ -d "$src/lib" ] && ok "plugins/remote-session/lib/ exists" || bad "plugins/remote-session/lib/ is missing"
[ -s "$src/lib/README.md" ] && ok "and it tracks a README.md" || bad "lib/README.md is missing or empty"

echo "== the entry sources lib/caller-*.sh, in name order, and nothing else"
run "$inst/bin/remote-session" nosuchcommand
[ "$rc" = 64 ] && ok "an unknown command still ends in a usage error (64)" || bad "unknown command: exit $rc: $out"
grep -q 'PROBE-0 sourced' <<<"$out" && grep -q 'PROBE-1 sourced' <<<"$out" && ok "both caller probes were sourced" || bad "caller probes not sourced: $out"
[ "$(grep -n 'PROBE-' <<<"$out" | head -1 | cut -d: -f2-)" = "PROBE-0 sourced" ] && ok "in name order" || bad "order: $out"
grep -q 'NOT-A-CALLER' <<<"$out" && bad "a host-*.sh file was sourced" || ok "a host-*.sh file is not sourced"

echo "== through a linked file, a linked bin/ folder, and a ~/.local/bin-style link"
mkdir -p "$t/home/.local/bin"; ln -s "$inst/bin/remote-session" "$t/home/.local/bin/remote-session"
run "$t/home/.local/bin/remote-session" nosuchcommand
grep -q 'PROBE-0 sourced' <<<"$out" && ok "a link in ~/.local/bin finds the installPath's lib/" || bad "~/.local/bin link: exit $rc: $out"
mkdir -p "$t/dirlink"; ln -s "$inst/bin" "$t/dirlink/bin"
run "$t/dirlink/bin/remote-session" nosuchcommand
grep -q 'PROBE-0 sourced' <<<"$out" && ok "a bin/ folder reached through a link finds lib/" || bad "linked folder: exit $rc: $out"
mkdir -p "$t/chain/a"; ln -s "$t/home/.local/bin/remote-session" "$t/chain/a/rs2"; (cd "$t/chain/a" && ln -s rs2 rs3)
run "$t/chain/a/rs3" nosuchcommand
grep -q 'PROBE-0 sourced' <<<"$out" && ok "a chain of links, one of them relative, finds it too" || bad "chain: exit $rc: $out"
run "$t/home/.local/bin/remote-session" --version
[ "$rc" = 0 ] && [ "$out" = "remote-session $want" ] && ok "--version works through the link" || bad "--version: exit $rc: $out"
run "$t/home/.local/bin/remote-session" capabilities
[ "$rc" = 0 ] && grep -qx version <<<"$out" && ! grep -q PROBE <<<"$out" && ok "capabilities works through the link, before the loader" || bad "capabilities: exit $rc: $out"

echo "== no caller files: with only the README and the host files, one line naming lib/ and exit 5"
mkdir -p "$t/bare"; cp -R "$inst/bin" "$t/bare/bin"; cp -R "$inst/.claude-plugin" "$t/bare/.claude-plugin"; mkdir "$t/bare/lib"; echo "x" > "$t/bare/lib/README.md"; cp "$src"/lib/host-*.sh "$t/bare/lib/"   # no caller file: the command branches are in them, so there is nothing to run
run "$t/bare/bin/remote-session" nosuchcommand
[ "$rc" = 5 ] && [ "$(wc -l <<<"$out" | tr -d ' ')" = 1 ] && grep -q "$t/bare/lib/caller-" <<<"$out" && ok "exit 5, one line naming the caller files it looked for" || bad "bare lib: exit $rc: $out"
run "$t/bare/bin/remote-session" --version
[ "$rc" = 0 ] && [ "$out" = "remote-session $want" ] && ok "--version still prints" || bad "bare lib --version: exit $rc: $out"

echo "== lib/ missing"
mkdir -p "$t/nolib"; cp -R "$inst/bin" "$t/nolib/bin"; cp -R "$inst/.claude-plugin" "$t/nolib/.claude-plugin"
run "$t/nolib/bin/remote-session" idle
[ "$rc" = 5 ] && ok "idle exits 5" || bad "idle: exit $rc: $out"
[ "$(wc -l <<<"$out" | tr -d ' ')" = 1 ] && grep -q "$t/nolib/lib" <<<"$out" && ok "with one line naming the folder it looked for" || bad "the line: $out"
run "$t/nolib/bin/remote-session" --version
[ "$rc" = 0 ] && [ "$out" = "remote-session $want" ] && ok "--version still prints" || bad "--version: exit $rc: $out"
run "$t/nolib/bin/remote-session" --help
[ "$rc" = 0 ] && grep -q '^Usage: remote-session' <<<"$out" && ok "--help still prints" || bad "--help: exit $rc: $out"
run "$t/nolib/bin/remote-session" capabilities
[ "$rc" = 0 ] && grep -qx version <<<"$out" && ok "capabilities still prints" || bad "capabilities: exit $rc: $out"
# its own folder can't be found ($0 names a folder that is not there): RS_ROOT is empty, and the check must not look at /lib
run bash -c "$(cat "$inst/bin/remote-session")" "$t/gone/bin/remote-session" idle
[ "$rc" = 5 ] && [ "$(wc -l <<<"$out" | tr -d ' ')" = 1 ] && grep -q "can't find its lib/" <<<"$out" && ok "an unfindable own folder exits 5 too, never reading /lib" || bad "own folder unfindable: exit $rc: $out"
run env -u REMOTE_SESSION_HOST XDG_CONFIG_HOME="$t/noconf" "$t/nolib/bin/remote-session" idle
[ "$rc" = 64 ] && grep -q 'no host' <<<"$out" && ok "the no-host check comes before the loader (64, no host)" || bad "no host: exit $rc: $out"

rs_summary
