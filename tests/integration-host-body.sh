#!/usr/bin/env bash
# integration-host-body.sh: the host's half of remote-session (REMOTE, the body remote() sends over ssh) lives in lib/host-<n>-<part>.sh files
# that the entry joins in name order, and the body it sends is today's, byte for byte. tests/fixtures-host/remote-body.txt is
# $REMOTE as the old single-file script built it (the here-document, read by `read -r -d ''`), extracted at the base of the split by
# the old code. Checks: the entry's own ssh stdin ends with the fixture exactly (a fake ssh keeps what it is sent); the helper in
# tests/lib/host-body.sh builds the same body; two or more host files exist and each, and the entry, is under 45,000 bytes (so a
# tool that reads 50 KB reads each whole); with lib/ holding no host file, or one that can't be read, a command that needs the body
# prints one line naming lib/ and exits 5, and --version, --help and capabilities still work. Offline: no tmux, claude or real ssh.
# Usage: tests/integration-host-body.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
src=$(cd "$(dirname "$0")/.." && pwd)
fix=$src/tests/fixtures-host/remote-body.txt
rs_tmpdir
mkdir -p "$t/bin" "$t/noconf"
# a fake ssh: keeps the script it is sent on stdin, prints nothing, exits 0
printf '%s\n' '#!/usr/bin/env bash' 'cat > "$SENT"' > "$t/bin/ssh"; chmod +x "$t/bin/ssh"
run() { out=$(env PATH="$t/bin:/usr/bin:/bin" SENT="$t/sent" XDG_CONFIG_HOME="$t/noconf" REMOTE_SESSION_HOST=fake-host "$@" 2>&1); rc=$?; }

echo "== the fixture is there"
[ -s "$fix" ] && ok "tests/fixtures-host/remote-body.txt is committed" || bad "the fixture is missing or empty"
n=$(wc -c < "$fix" | tr -d ' ')

echo "== the body the entry sends ends with the fixture, byte for byte"
rm -f "$t/sent"; run "$src/bin/remote-session" idle some-name
if [ -f "$t/sent" ]; then
  total=$(wc -c < "$t/sent" | tr -d ' ')
  tail -c "$n" <(head -c $((total - 1)) "$t/sent") | cmp -s - "$fix" && [ "$(tail -c 1 "$t/sent" | od -An -c | tr -d ' ')" = '\n' ] \
    && ok "the sent body ends with the $n-byte fixture, then the here-string's newline" || bad "the sent body does not end with the fixture"
  head -n 1 "$t/sent" | grep -q '^set -- ' && ok "after the set -- line the caller sends, as before" || bad "the body does not open with its set -- line"
else
  bad "the entry sent nothing to ssh: exit $rc: $out"
fi

echo "== the helper builds the same body"
if [ -f "$src/tests/lib/host-body.sh" ]; then
  . "$src/tests/lib/host-body.sh"
  rs_host_body "$src" > "$t/built"
  cmp -s "$t/built" "$fix" && ok "rs_host_body prints the fixture exactly" || bad "rs_host_body differs from the fixture"
else
  bad "tests/lib/host-body.sh is missing"
fi

echo "== the host files, and the sizes"
files=$(ls "$src"/lib/host-*.sh 2>/dev/null); count=$(grep -c . <<<"$files")
[ "$count" -ge 2 ] && ok "$count host files under lib/" || bad "want two or more lib/host-*.sh files, found $count"
for f in $files "$src/bin/remote-session"; do
  s=$(wc -c < "$f" | tr -d ' ')
  [ "$s" -lt 45000 ] && ok "$(basename "$f"): $s bytes, under 45,000" || bad "$f: $s bytes (want under 45,000)"
done
for f in $files; do
  case $(basename "$f") in host-[0-9]*-*.sh) ok "$(basename "$f") is named host-<n>-<part>.sh" ;; *) bad "$f is not named host-<n>-<part>.sh" ;; esac
done

echo "== lib/ without a readable host file"
inst=$t/inst; mkdir -p "$inst/lib"; cp -R "$src/bin" "$inst/bin"; cp -R "$src/.claude-plugin" "$inst/.claude-plugin"
cp "$src/lib/README.md" "$inst/lib/README.md"
for f in "$src"/lib/caller-*.sh; do [ ! -f "$f" ] || cp "$f" "$inst/lib/"; done
rm -f "$t/sent"; run "$inst/bin/remote-session" idle some-name
[ "$rc" = 5 ] && [ "$(wc -l <<<"$out" | tr -d ' ')" = 1 ] && grep -q 'lib' <<<"$out" && [ ! -e "$t/sent" ] \
  && ok "lib/ with the README only: one line naming lib/, exit 5, nothing sent: $out" || bad "empty lib/: exit $rc, sent=$([ -e "$t/sent" ] && echo yes || echo no): $out"
for c in --version --help capabilities; do
  run "$inst/bin/remote-session" $c
  [ "$rc" = 0 ] && ok "$c still works with no host file" || bad "$c with no host file: exit $rc: $out"
done
if [ "$(id -u)" != 0 ]; then
  cp "$src"/lib/host-*.sh "$inst/lib/" 2>/dev/null; first=$(ls "$inst"/lib/host-*.sh 2>/dev/null | head -1)
  if [ -n "$first" ]; then
    chmod 000 "$first"; rm -f "$t/sent"; run "$inst/bin/remote-session" idle some-name; chmod 644 "$first"
    [ "$rc" = 5 ] && [ "$(wc -l <<<"$out" | tr -d ' ')" = 1 ] && grep -q 'lib' <<<"$out" && [ ! -e "$t/sent" ] \
      && ok "an unreadable host file: one line naming lib/, exit 5, nothing sent" || bad "unreadable host file: exit $rc: $out"
  else
    bad "no host files to make unreadable"
  fi
fi

rs_summary
