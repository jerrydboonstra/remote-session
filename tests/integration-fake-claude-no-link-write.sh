#!/usr/bin/env bash
# integration-fake-claude-no-link-write.sh: the fake-claude helpers in tests/lib/common.sh never write through a link. When the
# destination is a symlink to another file (as a PATH-linking helper leaves it), rs_fake_claude and rs_claude_copy remove the
# link and make a regular file; the file the link pointed at keeps its content. On 2026-11-17 a test wrote through a link to the
# Mac's real claude binary and turned it into a 237-byte script. Everything here happens in temp folders under $t: the "real"
# file is a stand-in made by this script, never a program from the PATH or an install. Runs offline, starts no tmux, ssh or
# claude. Usage: tests/integration-fake-claude-no-link-write.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
rs_tmpdir

n=claude   # the name is held in a variable so tests/unit-no-fake-claude-copies.sh reads no fake claude of its own here
real=$t/real/stand-in
mkdir -p "$t/real" "$t/bin"
# fresh <case>: a stand-in "real" file with known content and a bin folder whose claude is a link to it
fresh() { printf '#!/bin/sh\necho the real one\n' > "$real"; chmod +x "$real"; sum=$(cksum < "$real"); mkdir -p "$t/$1"; rm -f "$t/$1/$n"; ln -s "$real" "$t/$1/$n"; }
# check <case> <what>: the stand-in is unchanged and the destination is now a regular file
check() {
  [ "$(cksum < "$real")" = "$sum" ] && ok "$2: the file the link pointed at is unchanged" || bad "$2: the file the link pointed at was written through ($(head -c 80 "$real"))"
  [ ! -L "$t/$1/$n" ] && [ -f "$t/$1/$n" ] && ok "$2: the destination is a regular file" || bad "$2: the destination is still a link"
}

echo "== rs_fake_claude (stdin form) on a link"
fresh stdin
rs_fake_claude "$t/stdin/$n" <<'EOS'
#!/bin/sh
echo fake
EOS
check stdin "stdin form"
[ -x "$t/stdin/$n" ] && grep -q '^echo fake' "$t/stdin/$n" && ok "stdin form: the new file is the executable fake" || bad "stdin form: the new file is not the fake"

echo "== rs_fake_claude (copy and script form) on a link"
fresh wrap
rs_fake_claude "$t/wrap/$n" "$t/real/copy" "$t/real/script.sh"
check wrap "copy form"
grep -q 'exec' "$t/wrap/$n" && ok "copy form: the new file is the wrapper" || bad "copy form: the new file is not the wrapper"

echo "== rs_claude_copy on a link (cat copy)"
fresh copy
rs_claude_copy cat "$t/copy/$n"
check copy "cat copy"

echo "== rs_claude_copy on a link (bash link form)"
fresh blink
rs_claude_copy bash "$t/blink/$n"
# the bash form makes its destination a link to bash by design, so this case checks the stand-in and that the link no longer leads to it
[ "$(cksum < "$real")" = "$sum" ] && ok "bash link: the file the link pointed at is unchanged" || bad "bash link: the file the link pointed at was written through"
[ "$(readlink "$t/blink/$n")" != "$real" ] && [ -e "$t/blink/$n" ] && ok "bash link: the destination no longer leads to the stand-in" || bad "bash link: the destination still leads to the stand-in"

echo "== rs_claude_copy: a link in a later destination"
fresh later
mkdir -p "$t/first"
rs_claude_copy cat "$t/first/$n" "$t/later/$n"
check later "later destination"

echo "== rs_fake_ssh on a link"
fresh ssh; rm -f "$t/ssh/$n"; mkdir -p "$t/bin"; rm -f "$t/bin/ssh"; ln -s "$real" "$t/bin/ssh"
rs_fake_ssh
[ "$(cksum < "$real")" = "$sum" ] && ok "rs_fake_ssh: the file the link pointed at is unchanged" || bad "rs_fake_ssh: the file the link pointed at was written through"
[ ! -L "$t/bin/ssh" ] && [ -x "$t/bin/ssh" ] && ok "rs_fake_ssh: the destination is a regular executable file" || bad "rs_fake_ssh: the destination is still a link"

echo "== a hard link is never written through either"
fresh hard; rm -f "$t/hard/$n"; ln "$real" "$t/hard/$n"
rs_fake_claude "$t/hard/$n" <<'EOS'
#!/bin/sh
echo fake
EOS
[ "$(cksum < "$real")" = "$sum" ] && ok "hard link: the other name is unchanged" || bad "hard link: the other name was written through"

rs_summary
