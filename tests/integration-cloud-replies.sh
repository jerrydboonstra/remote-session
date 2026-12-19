#!/usr/bin/env bash
# integration-cloud-replies.sh: `cloud --replies` and `reply` for a cloud session. A local bare repository stands in for GitHub (git's url.insteadOf
# maps https://github.com/example/rep to it for the caller), a fake claude stands in for claude --cloud and claude -p --cloud, and a fake git
# answers the public-repo check (public, private or unknown) and logs the environment every git call ran under. The footer's own block is run
# as the session would run it: in a shallow clone, under a pre-push hook that fails, with no git identity. Offline, in a throwaway HOME and its
# own tmux server (TMUX_TMPDIR), local mode. Usage: tests/integration-cloud-replies.sh
set -uo pipefail
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs in"; exit 2; }
command -v python3 >/dev/null 2>&1 || { echo "needs python3"; exit 2; }
. "$(dirname "$0")/lib/common.sh"
root=$(cd "$(dirname "$0")/.." && pwd); here=$root/bin
rs_tmpdir tmux
real_git=$(command -v git)
unset TMUX GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS REMOTE_SESSION_MODEL; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local
mkdir -p "$HOME/runs" "$t/bin"; echo {} > "$HOME/.claude.json"
S=$HOME/.local/state/remote-session
rs_trust_stub
if ! realpath -m / >/dev/null 2>&1; then
  g=$(command -v grealpath || echo /opt/homebrew/bin/grealpath)
  [ -x "$g" ] || { echo "needs GNU realpath (brew install coreutils)"; exit 2; }
  ln -s "$g" "$t/bin/realpath"
fi
# GitHub, for the caller: https://github.com/example/rep is the bare repository $t/gh.git
"$real_git" init -q --bare -b main "$t/gh.git"
printf '[url "%s"]\n\tinsteadOf = https://github.com/example/rep\n' "$t/gh.git" > "$t/gitconfig"
export GIT_CONFIG_GLOBAL=$t/gitconfig
# the fake claude: --cloud <prompt> keeps the prompt and prints a session address; -p <text> --cloud <id> keeps the text and says it was sent
rs_fake_claude "$t/bin/claude" <<EOF
#!/usr/bin/env bash
if [ "\${1:-}" = -p ]; then
  [ ! -e "$t/sendfail" ] || { echo "no such session"; exit 1; }
  printf '%s' "\$2" > "$t/send.last"; : >> "$t/sends"; echo "Sent to cloud session"; exit 0
fi
prev=""; for a in "\$@"; do [ "\$prev" != --cloud ] || printf '%s' "\$a" > "$t/prompt.last"; prev=\$a; done
: >> "$t/starts"
[ ! -e "$t/startfail" ] || { echo "Error: no"; exit 1; }
echo "Created cloud session: https://claude.ai/code/session_01FAKE"
EOF
chmod +x "$t/bin/claude"
# the fake git: the public check (ls-remote without --exit-code) is answered from $t/pubmode; every call logs the settings it ran under; the rest is real git
cat > "$t/bin/git" <<EOF
#!/usr/bin/env bash
printf '%s|cfgcount=%s|home=%s|nosys=%s|glob=%s|prompt=%s|cwd=%s\n' "\$*" "\${GIT_CONFIG_COUNT:-}" "\$HOME" "\${GIT_CONFIG_NOSYSTEM:-}" "\${GIT_CONFIG_GLOBAL:-}" "\${GIT_TERMINAL_PROMPT:-}" "\$PWD" >> "$t/git.log"
case " \$* " in *" ls-remote "*) case " \$* " in *" --exit-code "*) ;; *)
  case \$(cat "$t/pubmode") in
    public) exit 0 ;;
    private) echo "fatal: could not read Username for 'https://github.com': terminal prompts disabled" >&2; exit 128 ;;
    *) echo "fatal: unable to access 'https://github.com/example/rep/': Could not resolve host: github.com" >&2; exit 128 ;;
  esac ;; esac ;; esac
exec "$real_git" "\$@"
EOF
chmod +x "$t/bin/git"
rs() { out=$("$here/remote-session" "$@" 2>"$t/err"); rc=$?; err=$(cat "$t/err"); }
new_checkout() {   # <folder>
  "$real_git" init -q -b main "$HOME/runs/$1"; "$real_git" -C "$HOME/runs/$1" -c user.name=t -c user.email=t@t commit -q --allow-empty -m seed
  "$real_git" -C "$HOME/runs/$1" remote add origin "${2:-https://github.com/example/rep.git}"
}
for d in a b c d e f g h; do new_checkout "$d"; done
new_checkout other https://example.invalid/x/y.git
echo public > "$t/pubmode"
rec() { sed -n "$2p" "$S/$1.cloud-replies"; }
# block <file>: the footer's block, between its ( and ) lines
block() { awk '/^\($/ {f=1; next} /^\)$/ {f=0} f' "$1"; }
# session <name>: a clone as the cloud session has it: shallow, a pre-push hook that fails, no identity; origin is the bare repo the session may push to
session() {
  rm -rf "$t/co-$1"; "$real_git" clone -q --depth 1 "file://$t/seed.git" "$t/co-$1" 2>/dev/null
  "$real_git" -C "$t/co-$1" remote set-url origin "$t/gh.git"
  printf '#!/bin/sh\nexit 1\n' > "$t/co-$1/.git/hooks/pre-push"; chmod +x "$t/co-$1/.git/hooks/pre-push"
}
"$real_git" init -q -b main "$t/seedw"; "$real_git" -C "$t/seedw" -c user.name=t -c user.email=t@t commit -q --allow-empty -m one
"$real_git" -C "$t/seedw" -c user.name=t -c user.email=t@t commit -q --allow-empty -m two
"$real_git" clone -q --bare "$t/seedw" "$t/seed.git"
# run_block <name> <promptfile> <answer text>: write the answer file the footer names, run the block in the session's clone as the session would
run_block() {
  local f; block "$2" > "$t/blk-$1.sh"; f=$(sed -n 's/^f=\([^;]*\);.*/\1/p' "$t/blk-$1.sh"); printf '%s' "$3" > "$f"; BLKFILE=$f
  ( cd "$t/co-$1" && env -u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL -u GIT_COMMITTER_NAME -u GIT_COMMITTER_EMAIL HOME="$t/nohome" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.useConfigOnly GIT_CONFIG_VALUE_0=true \
      bash -c "$(printf '(\n%s\n)' "$(cat "$t/blk-$1.sh")")" ) >"$t/blk-$1.out" 2>&1; local r=$?; rm -f "$f"; return $r
}
replies_files() { "$real_git" -C "$t/gh.git" ls-tree -r --name-only remote-session-replies 2>/dev/null | tr '\n' ' '; }

echo "== no --replies: the prompt is byte for byte as it was, and reply says so"
rm -f "$t/starts" "$t/sends"
rs cloud a a --model sonnet "plain prompt"
[ "$rc" = 0 ] && [ "$(cat "$t/prompt.last")" = "plain prompt" ] && ok "the prompt sent is exactly the prompt given" || bad "start: exit $rc [$out $err], prompt [$(cat "$t/prompt.last" 2>/dev/null)]"
[ ! -e "$S/a.cloud-replies" ] && ok "no reply record" || bad "a record was made"
rs reply a; [ "$rc" = 5 ] && [ -z "$out" ] && grep -q 'started without --replies' <<<"$err" && grep -q 'https://claude.ai/code/session_01FAKE' <<<"$err" && ok "reply: exit 5, started without --replies, with the page" || bad "reply: exit $rc [$out] [$err]"
rs send a "second"; [ "$rc" = 0 ] && [ "$(cat "$t/send.last")" = second ] && grep -q 'no reply comes back here' <<<"$out" && ok "send is as it was: same text, same line" || bad "send: exit $rc [$out] [$(cat "$t/send.last")]"
rs stop a >/dev/null

echo "== --replies: the prompt, the footer, the record"
rm -f "$t/git.log"
rs cloud b b --model sonnet --replies "do the work"
[ "$rc" = 0 ] && ok "it starts" || bad "start: exit $rc [$out $err]"
grep -q 'is public: anyone can read this session' <<<"$err" && grep -q 'example/rep is public' <<<"$err" && ok "a public repo warns on stderr, and still starts" || bad "no public warning: [$err]"
case $(cat "$t/prompt.last") in "do the work"$'\n'$'\n'"---"*) ok "the prompt comes first, the footer after" ;; *) bad "prompt: [$(cat "$t/prompt.last")]" ;; esac
tok=$(rec b 1); [[ $tok =~ ^[A-Za-z0-9]{24}$ ]] && [ "$(rec b 2)" = 1 ] && [ "$(rec b 3)" = https://github.com/example/rep ] && ok "record: token, n=1, the address" || bad "record: [$(cat "$S/b.cloud-replies")]"
grep -q "remote-session-replies" "$t/prompt.last" && grep -q "b-$tok/1.md" "$t/prompt.last" && ok "the footer names the branch and this prompt's file" || bad "footer text"
cp "$t/prompt.last" "$t/p-b1"
rs reply b; [ "$rc" = 8 ] && [ -z "$out" ] && grep -q 'no reply from b yet' <<<"$err" && grep -q 'claude.ai/code/session_01FAKE' <<<"$err" && ok "no branch yet: exit 8, the line, the page" || bad "no branch: exit $rc [$out] [$err]"

echo "== the footer's block, as the session runs it (shallow clone, a pre-push hook that fails, no identity)"
session b
before=$("$real_git" -C "$t/co-b" rev-parse HEAD); idx=$("$real_git" -C "$t/co-b" ls-files -s | md5sum 2>/dev/null || "$real_git" -C "$t/co-b" ls-files -s | md5)
refs=$("$real_git" -C "$t/co-b" for-each-ref | md5sum 2>/dev/null || "$real_git" -C "$t/co-b" for-each-ref | md5)
run_block b "$t/p-b1" $'The answer\nline two \xe2\x9c\x93'; brc=$?
[ "$brc" = 0 ] && ok "the block ends 0" || bad "block: exit $brc: $(cat "$t/blk-b.out")"
[ "$("$real_git" -C "$t/gh.git" log -1 --format=%an remote-session-replies)" = remote-session ] && ok "the commit has its own author, with no git identity set" || bad "commit author"
[ "$(replies_files)" = "b-$tok/1.md " ] && ok "the branch holds only that reply file" || bad "branch files: [$(replies_files)]"
[ "$("$real_git" -C "$t/co-b" rev-parse HEAD)" = "$before" ] && [ -z "$("$real_git" -C "$t/co-b" status --porcelain)" ] && [ "$("$real_git" -C "$t/co-b" rev-parse --abbrev-ref HEAD)" = main ] && ok "the checkout's branch, files and HEAD are unchanged" || bad "the checkout changed"
[ "$("$real_git" -C "$t/co-b" ls-files -s | { md5sum 2>/dev/null || md5; })" = "$idx" ] && ok "the index is unchanged" || bad "the index changed"
[ "$("$real_git" -C "$t/co-b" rev-parse --is-shallow-repository)" = true ] && ok "a shallow clone stays shallow" || bad "the clone became full"
[ "$("$real_git" -C "$t/co-b" for-each-ref | { md5sum 2>/dev/null || md5; })" = "$refs" ] && ok "no ref of the checkout was made or moved" || bad "refs changed"
rs reply b; [ "$rc" = 0 ] && [ "$out" = $'The answer\nline two \xe2\x9c\x93' ] && [ -z "$err" ] && ok "reply prints the text: exit 0, stderr empty" || bad "reply: exit $rc [$out] [$err]"
grep -q 'GIT_TERMINAL_PROMPT\|prompt=0' "$t/git.log" && grep 'ls-remote --exit-code' "$t/git.log" | grep -q 'prompt=0' && ok "the caller's git never asks for a password (GIT_TERMINAL_PROMPT=0)" || bad "caller's git env: $(grep -c . "$t/git.log") lines"

echo "== a second prompt: only the reply to an earlier prompt is not the latest; a timed-out send is not reused"
rs send b "next step"; [ "$rc" = 0 ] && grep -q 'reply may come back through git' <<<"$out" && [ "$(rec b 2)" = 2 ] && ok "send: n goes up to 2, the line says reply" || bad "send: exit $rc [$out] n=$(rec b 2)"
case $(cat "$t/send.last") in "next step"$'\n'$'\n'"---"*"b-$tok/2.md"*) ok "the footer follows, for file 2" ;; *) bad "send text: [$(cat "$t/send.last")]" ;; esac
rs reply b; [ "$rc" = 8 ] && [ -z "$out" ] && ok "only prompt 1's reply is in the branch: exit 8, nothing on stdout" || bad "earlier reply shown: exit $rc [$out]"
touch "$t/sendfail"; rs send b "lost"; [ "$rc" != 0 ] && [ "$(rec b 2)" = 3 ] && ok "a failed send still used n=3" || bad "failed send: exit $rc n=$(rec b 2)"
rm -f "$t/sendfail"
cp "$t/send.last" "$t/p-b2"; rs reply b; [ "$rc" = 8 ] && ok "the last send timed out: exit 8" || bad "after failed send: exit $rc [$out]"
rs send b "again"; cp "$t/send.last" "$t/p-b4"; [ "$(rec b 2)" = 4 ] && ok "n is never used again (4 next)" || bad "n: $(rec b 2)"
run_block b "$t/p-b4" "reply four"; rs reply b; [ "$rc" = 0 ] && [ "$out" = "reply four" ] && ok "the reply to prompt 4 is the latest" || bad "reply 4: exit $rc [$out]"

echo "== a slash command gets no footer, and n goes up, so reply finds no file"
rs send b "/compact"; [ "$rc" = 0 ] && [ "$(cat "$t/send.last")" = /compact ] && [ "$(rec b 2)" = 5 ] && ok "no footer; n=5" || bad "slash: exit $rc [$(cat "$t/send.last")] n=$(rec b 2)"
rs reply b; [ "$rc" = 8 ] && [ -z "$out" ] && ok "reply: exit 8" || bad "after slash: exit $rc [$out]"

echo "== a name used before: the new token never shows the old session's reply"
rs stop b >/dev/null; [ ! -e "$S/b.cloud-replies" ] && ok "stop removes the record" || bad "stop left the record"
rs cloud b b --model sonnet --replies "again"; tok2=$(rec b 1)
[ "$tok2" != "$tok" ] && [ -n "$tok2" ] && ok "a new token" || bad "same token"
rs reply b; [ "$rc" = 8 ] && [ -z "$out" ] && ok "the old file is in the branch, and reply exits 8" || bad "old reply shown: exit $rc [$out]"
rs stop b >/dev/null

echo "== two sessions push at the same moment: both replies arrive"
for n in c d; do rs cloud $n $n --model sonnet --replies "go $n" >/dev/null 2>&1; cp "$t/prompt.last" "$t/p-$n"; session $n; done
# the first push to arrive is held in the bare repository for a second, so the other meets a moved branch
printf '#!/bin/sh\n[ -e "%s/held" ] || { : > "%s/held"; sleep 1; }\nexit 0\n' "$t" "$t" > "$t/gh.git/hooks/pre-receive"; chmod +x "$t/gh.git/hooks/pre-receive"
rm -f "$t/held"
( run_block c "$t/p-c" "from c" ) & ( run_block d "$t/p-d" "from d" ) & wait
rm -f "$t/gh.git/hooks/pre-receive"
rs reply c; r1=$out; rc1=$rc; rs reply d
[ "$rc1" = 0 ] && [ "$r1" = "from c" ] && [ "$rc" = 0 ] && [ "$out" = "from d" ] && ok "both replies are there" || bad "c: $rc1 [$r1], d: $rc [$out], files: $(replies_files)"
rs stop c >/dev/null; rs stop d >/dev/null

echo "== the caller can't read the repo, or the record holds another kind of address: exit 5, nothing run, no password asked"
rs cloud e e --model sonnet --replies "x" >/dev/null 2>&1
printf '[url "%s/nowhere.git"]\n\tinsteadOf = https://github.com/example/rep\n' "$t" > "$t/gitconfig"
rs reply e; [ "$rc" = 5 ] && [ -z "$out" ] && grep -q "couldn't read https://github.com/example/rep" <<<"$err" && grep -q 'claude.ai/code/session_01FAKE' <<<"$err" && ok "unreadable: exit 5, git's reason and the page" || bad "unreadable: exit $rc [$out] [$err]"
printf '[url "%s"]\n\tinsteadOf = https://github.com/example/rep\n' "$t/gh.git" > "$t/gitconfig"
tk=$(rec e 1)
for a in 'https://evil.example/x/y' "file://$t/gh.git" 'https://github.com/example/rep;touch$IFS'"$t/pwned" 'ssh://git@github.com/example/rep' 'https://github.com/example'; do
  printf '%s\n1\n%s\n' "$tk" "$a" > "$S/e.cloud-replies"; : > "$t/git.log"
  rs reply e; [ "$rc" = 5 ] && [ -z "$out" ] && [ ! -s "$t/git.log" ] && [ ! -e "$t/pwned" ] && ok "refused with no git run: $a" || bad "address $a: exit $rc [$out] git calls: $(cat "$t/git.log")"
done
rs stop e >/dev/null

echo "== the public check: public, private, unknown; whatever the host's own git settings are"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0='url.https://example.invalid/.insteadOf' GIT_CONFIG_VALUE_0='https://github.com/'
for m in public private unknown; do
  echo $m > "$t/pubmode"; : > "$t/git.log"
  rs cloud f f --model sonnet --replies "x"; cs=$rc; startout=$err; rs stop f >/dev/null 2>&1; err=$startout
  case $m in
    public) grep -q 'example/rep is public: anyone can read this session' <<<"$err" ;;
    private) ! grep -qi 'public' <<<"$err" ;;
    unknown) grep -q 'could not tell whether example/rep is public' <<<"$err" ;;
  esac && [ "$cs" = 0 ] && ok "$m: stderr as point 7 says, and it starts" || bad "$m: exit $cs [$err]"
  line=$(grep 'ls-remote' "$t/git.log" | grep -v -- '--exit-code' | head -1)
  [[ $line == *"credential.helper="* ]] && [[ $line == *"cfgcount=|"* ]] && [[ $line == *"nosys=1|glob=/dev/null|prompt=0"* ]] && ok "$m: the check ran with no environment, system or user git settings, no password helper, no prompt" || bad "$m check ran as: [$line]"
  h=$(sed -n 's/.*|home=\([^|]*\)|.*/\1/p' <<<"$line"); c=$(sed -n 's/.*|cwd=//p' <<<"$line")
  [ -n "$h" ] && [ "$h" = "$c" ] && [ "$h" != "$HOME" ] && ok "$m: from an empty folder that is its home, not a checkout" || bad "$m: home [$h] cwd [$c]"
done
unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0; echo public > "$t/pubmode"

echo "== refusals: an origin that isn't a GitHub https address; a prompt over 120000 bytes"
rm -f "$t/starts"; rs cloud other other --model sonnet --github https://github.com/example/rep.git --replies "x" 2>/dev/null; true
rs cloud other other --model sonnet --replies "x"; [ "$rc" = 5 ] && [ ! -e "$S/other.cloud-replies" ] && [ ! -e "$S/other.cloud" ] && ok "a non-GitHub origin: exit 5, nothing kept" || bad "other: exit $rc [$err]"
big=$(head -c 120001 /dev/zero | tr '\0' x); rm -f "$t/starts" "$t/prompt.last"
rs cloud g g --model sonnet --replies "$big"; [ "$rc" = 5 ] && [ ! -e "$t/starts" ] && [ ! -e "$S/g.cloud-replies" ] && [ ! -e "$S/g.cloud" ] && grep -q '120000' <<<"$err" && ok "an oversize start: exit 5, nothing sent, no record" || bad "big start: exit $rc [$err]"
rs cloud g g --model sonnet --replies "ok"; n0=$(rec g 2); rm -f "$t/sends"
rs send g "$big"; [ "$rc" = 5 ] && [ ! -e "$t/sends" ] && [ "$(rec g 2)" = "$n0" ] && ok "an oversize send: exit 5, nothing sent, n not raised" || bad "big send: exit $rc n=$(rec g 2) [$err]"
rs stop g >/dev/null

echo "== a failed start leaves no record; a record an earlier start left goes before the next start"
touch "$t/startfail"; rs cloud h h --model sonnet --replies "x"; rm -f "$t/startfail"
[ "$rc" != 0 ] && [ ! -e "$S/h.cloud-replies" ] && [ ! -e "$S/h.cloud" ] && ok "failed start: no record" || bad "failed start: exit $rc, files $(ls "$S" | tr '\n' ' ')"
printf 'abc\n7\nhttps://github.com/example/rep\n' > "$S/h.cloud-replies"
rs cloud h h --model sonnet "plain"; [ "$rc" = 0 ] && [ ! -e "$S/h.cloud-replies" ] && ok "a start without --replies removes an old record" || bad "stale record kept"
rs stop h >/dev/null

echo "== control characters in a cloud reply never reach stdout"
rs cloud a a --model sonnet --replies "x" >/dev/null 2>&1; cp "$t/prompt.last" "$t/p-a"; session a
run_block a "$t/p-a" $'ok\x1b[31m red\x07 bell\x00 end'
rs reply a; [ "$rc" = 0 ] && ! printf '%s' "$out" | LC_ALL=C grep -q $'[\x01-\x08\x0b-\x1f]' && grep -q 'ok' <<<"$out" && ok "controls dropped: [$out]" || bad "controls: exit $rc [$(printf %s "$out" | od -c | head -3)]"
rs stop a >/dev/null
echo "== an empty answer file is exit 8"
rs cloud a a --model sonnet --replies "x" >/dev/null 2>&1; cp "$t/prompt.last" "$t/p-a"; session a
f=$(block "$t/p-a" | sed -n 's/^f=\([^;]*\);.*/\1/p'); : > "$f"
"$real_git" -C "$t/co-a" fetch -q "$t/gh.git" remote-session-replies 2>/dev/null
ta=$(rec a 1); empty=$("$real_git" -C "$t/gh.git" hash-object -w --stdin </dev/null)
ix=$t/ix; par=$("$real_git" -C "$t/gh.git" rev-parse remote-session-replies)
GIT_INDEX_FILE=$ix "$real_git" -C "$t/gh.git" read-tree "$par"; GIT_INDEX_FILE=$ix "$real_git" -C "$t/gh.git" update-index --add --cacheinfo "100644,$empty,a-$ta/1.md"
tr_=$(GIT_INDEX_FILE=$ix "$real_git" -C "$t/gh.git" write-tree)
cm=$(GIT_AUTHOR_NAME=x GIT_AUTHOR_EMAIL=x@x GIT_COMMITTER_NAME=x GIT_COMMITTER_EMAIL=x@x "$real_git" -C "$t/gh.git" commit-tree "$tr_" -p "$par" -m e); "$real_git" -C "$t/gh.git" update-ref refs/heads/remote-session-replies "$cm"
"$real_git" -C "$t/gh.git" cat-file -e "remote-session-replies:a-$ta/1.md" && [ "$("$real_git" -C "$t/gh.git" cat-file -s "remote-session-replies:a-$ta/1.md")" = 0 ] || bad "the empty file is not in the branch"
rs reply a; [ "$rc" = 8 ] && [ -z "$out" ] && ok "an empty file in the branch: exit 8" || bad "empty: exit $rc [$out]"
rs stop a >/dev/null

echo "== a step before the push fails: the block ends non-zero and pushes nothing (it does not report success)"
rs cloud a a --model sonnet --replies "x" >/dev/null 2>&1; cp "$t/prompt.last" "$t/p-a"; session a
mkdir -p "$t/shim"; printf '#!/bin/sh\n[ "$1" = commit-tree ] && exit 1\nexec "%s" "$@"\n' "$real_git" > "$t/shim/git"; chmod +x "$t/shim/git"
before=$("$real_git" -C "$t/gh.git" rev-parse remote-session-replies)
PATH="$t/shim:$PATH" run_block a "$t/p-a" "never pushed"; brc=$?
[ "$brc" != 0 ] && [ "$("$real_git" -C "$t/gh.git" rev-parse remote-session-replies)" = "$before" ] && ok "commit-tree fails: exit $brc, the branch is as it was" || bad "failing commit step: exit $brc"
rs reply a; [ "$rc" = 8 ] && ok "and reply finds no file: exit 8" || bad "reply after failed block: exit $rc [$out]"
echo "== a reply over 1000000 bytes is not read"
run_block a "$t/p-a" "$(head -c 1000001 /dev/zero | tr '\0' y)"
rs reply a; [ "$rc" = 5 ] && [ -z "$out" ] && grep -q 'over 1000000 bytes' <<<"$err" && ok "oversize reply: exit 5, nothing on stdout" || bad "oversize: exit $rc [${out:0:20}] [$err]"
rs stop a >/dev/null
echo "== the 120000-byte line: exactly 120000 goes, one more is refused"
rs cloud g g --model sonnet --replies "p" >/dev/null 2>&1; fl=$(( $(wc -c < "$t/prompt.last") - 1 )); rs stop g >/dev/null
exact=$(head -c $((120000 - fl)) /dev/zero | tr '\0' x); rm -f "$t/prompt.last"
rs cloud g g --model sonnet --replies "$exact"; [ "$rc" = 0 ] && [ "$(wc -c < "$t/prompt.last" | tr -d ' ')" = 120000 ] && ok "a prompt that is exactly 120000 bytes with its footer is sent" || bad "exact: exit $rc [$err] size $(wc -c < "$t/prompt.last")"
rs stop g >/dev/null; rs cloud g g --model sonnet --replies "${exact}y"; [ "$rc" = 5 ] && ok "one byte more is refused" || bad "over by one: exit $rc"
echo "== the host's answer with an extra field is not read; the temporary folder is gone after a reply"
rs cloud e e --model sonnet --replies "x" >/dev/null 2>&1; tk=$(rec e 1); printf '%s\n1\nhttps://github.com/example/rep extra\n' "$tk" > "$S/e.cloud-replies"
rs reply e; [ "$rc" = 5 ] && [ -z "$out" ] && ok "an address with a trailing field: exit 5" || bad "extra field: exit $rc [$out]"
printf '%s\n1\nhttps://github.com/example/rep\n' "$tk" > "$S/e.cloud-replies"; mkdir -p "$t/tmpd"; TMPDIR=$t/tmpd rs reply e
[ -z "$(ls "$t/tmpd")" ] && ok "no temporary folder is left after a reply (exit $rc)" || bad "left: $(ls "$t/tmpd")"
rs stop e >/dev/null
echo "== capabilities lists cloud-replies; usage names --replies"
caps=$("$here/remote-session" capabilities); grep -qx cloud-replies <<<"$caps" && ok "capabilities: cloud-replies" || bad "no cloud-replies capability"
hlp=$("$here/remote-session" --help 2>&1); grep -q -- '--replies' <<<"$hlp" && ok "help names --replies" || bad "help does not name --replies"
rs_summary
