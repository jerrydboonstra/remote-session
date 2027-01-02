#!/usr/bin/env bash
# integration-reply.sh: `reply <name>` prints the reply a session on a host gave to the last message this version sent it, and says when
# that was sent; every other case is exit 8 or idle's own word and code. A fake claude (a copy of cat, named as claude's binary is) in a
# throwaway tmux server in local mode; this script runs the REAL hook script (reply-hook.sh, the one `start` installs) on saved inputs,
# after the text arrives, as Claude Code would. tests/fixtures-hooks/*.jsonl are this item's contract test for Claude Code's hook
# input: real UserPromptSubmit and Stop inputs captured on 2026-12-17 (claude 2.1.351, ids and paths replaced); the fields reply reads,
# prompt, last_assistant_message and session_id, are checked there and the hook is run on them. Offline, Linux or a Mac.
# Usage: tests/integration-reply.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
command -v python3 >/dev/null 2>&1 || { echo "needs python3"; exit 2; }
root=$(cd "$(dirname "$0")/.." && pwd); here=$root/bin; fx=$root/tests/fixtures-hooks
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"
S=$HOME/.local/state/remote-session
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub
rs_claude_copy cat "$t/cat/claude"
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in --version) echo "9.9.9 (fake)"; exit ;; auth) echo '{"loggedIn": true, "authMethod": "fake"}'; exit ;; -p) echo OK; exit ;; esac
echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
b=\$(printf '─%.0s' \$(seq 1 40))
printf '%s\n%s\n%s\n  ⏸ manual mode on\n' "\$b" "❯ " "\$b"
exec "$t/cat/claude" > "$t/got.\$(basename "\$RS_EVENTS" .events)"
EOS
chmod +x "$t/bin/claude"
rs() { out=$("$here/remote-session" "$@" 2>"$t/err"); rc=$?; err=$(cat "$t/err"); }
# hook <name> <event> [json]: the installed hook, run as Claude Code runs it (the event as its argument, the JSON on stdin)
hook() { printf '%s' "${3:-{\}}" | RS_EVENTS=$S/$1.events "$S/reply-hook.sh" "$2"; }
# ups_json <prompt>, stop_json <message>: the captured inputs, with the one field set
ups_json() { python3 -I -c 'import json,sys; d=json.loads(open(sys.argv[1]).readline()); d["prompt"]=sys.argv[2]; print(json.dumps(d))' "$fx/UserPromptSubmit.jsonl" "$1"; }
stop_json() { python3 -I -c 'import json,sys; d=json.loads(open(sys.argv[1]).readline()); d["last_assistant_message"]=sys.argv[2]; print(json.dumps(d))' "$fx/Stop.jsonl" "$1"; }
# fire <name> <text> <hook json>: send <text>, and give the hook <json> as its UserPromptSubmit once the text's last line has
# reached the fake claude, as Claude Code logs the event only after the Enter. Fired sooner, on a busy host, it lands before send
# counts the events and send never sees it. The fake's file keeps earlier sends, so only what arrives from here on is looked at.
# When the text never arrives within the cap, nothing is fired and the failure line says so
fire() {
  local n=$1 text=$2 json=$3 from=0
  [ ! -f "$t/got.$n" ] || from=$(wc -c < "$t/got.$n" | tr -d ' ')
  rm -f "$t/unfired"
  ( for _ in $(seq 600); do   # poll: capped, about a minute or more
      if tail -c +"$((from + 1))" "$t/got.$n" 2>/dev/null | grep -qF -- "${text##*$'\n'}"; then hook "$n" UserPromptSubmit "$json"; exit; fi
      sleep 0.1 # poll
    done; : > "$t/unfired" ) &
  rs send "$n" "$text"; wait
  [ ! -e "$t/unfired" ] || err+=" (the text never reached claude, so no prompt event was fired)"
}
# turn <name> <text> [prompt-as-the-hook-sees-it]: send <text>; once it arrives the hook gets its UserPromptSubmit
turn() { fire "$1" "$2" "$(ups_json "${3-$2}")"; }
files() { ls "$S/$1".{asked,turn,reply} 2>/dev/null | sed "s|$S/$1\.||" | tr '\n' ' '; }

# age_asked <name> <seconds>: the saved time asked, moved that far into the past
age_asked() { python3 -I -c 'import sys, datetime as d
p, n = sys.argv[1], int(sys.argv[2])
lines = open(p).read().split("\n")
lines[2] = (d.datetime.now(d.timezone.utc) - d.timedelta(seconds=n)).strftime("%Y-%m-%dT%H:%M:%SZ")
open(p, "w").write("\n".join(lines))' "$S/$1.asked" "$2"; }

echo "== the captured inputs hold the fields reply reads"
python3 -I - "$fx" <<'PY' && ok "UserPromptSubmit: prompt, prompt_id, session_id; Stop: last_assistant_message, prompt_id, session_id" || bad "a captured field is missing"
import json, sys
d = sys.argv[1]
ups = [json.loads(l) for l in open(d + "/UserPromptSubmit.jsonl") if l.strip()]
stops = [json.loads(l) for l in open(d + "/Stop.jsonl") if l.strip()]
assert len(ups) == 5 and len(stops) == 5
assert all(isinstance(u["prompt"], str) and u["prompt_id"] and u["session_id"] for u in ups)
assert all(isinstance(s["last_assistant_message"], str) and s["prompt_id"] and s["session_id"] for s in stops)
PY

rs start r1 run --mode default --no-remote-control
[ "$rc" = 0 ] && ok "start" || bad "start: exit $rc: $out $err"
[ -x "$S/reply-hook.sh" ] && [ -f "$S/reply-hooks.json" ] && ok "start installs the hook and settings under this version's own names" || bad "no reply-hook.sh / reply-hooks.json"
[ ! -e "$S/hook.sh" ] && [ ! -e "$S/hooks.json" ] && ok "and leaves the older names alone (none made here)" || bad "the older names were written"

echo "== one line, then a multi-line non-English message under a C locale"
turn r1 "Reply with the single word ALPHA."
[ "$rc" = 0 ] && ok "send" || bad "send: exit $rc: $out $err"
rs reply r1; [ "$rc" = 1 ] && [ "$err" = busy ] && ok "a running turn: exit 1 and idle's word, busy" || bad "mid-turn reply: exit $rc: $out $err"
[ -z "$out" ] || bad "stdout was not empty mid-turn: $out"
hook r1 Stop "$(stop_json 'ALPHA')"
rs reply r1
[ "$rc" = 0 ] && [ "$out" = ALPHA ] && ok "prints the reply and exits 0" || bad "reply: exit $rc: [$out] $err"
if grep -qE '^remote-session: the reply to the message sent 20[0-9-]+T[0-9:]+Z \(([0-9]+s|[0-9]+ min) ago\)$' <<<"$err"; then
  ok "stderr names the time to the second and how long ago"
else bad "stderr: $err"; fi
[ "$(stat -c %a "$S/r1.asked" 2>/dev/null || stat -f %Lp "$S/r1.asked")" = 600 ] && ok ".asked is mode 600" || bad ".asked mode"
# 65 and not 90 or more, so a slow call has most of a minute before it reads "2 min"
age_asked r1 65; rs reply r1
if [ "$rc" = 0 ] && grep -qE '\(1 min ago\)$' <<<"$err"; then
  ok "a message sent 65 seconds ago reads 1 min ago"
else bad "65s old: exit $rc: $err"; fi
msg=$'First line: café ✓ 日本語\n\nThird line, after a blank one.\tTab kept.'
turn r1 $'Reply in three lines.\nSecond line of the message.'
hook r1 Stop "$(stop_json "$msg")"
out=$(LC_ALL=C LANG=C "$here/remote-session" reply r1 2>/dev/null); rc=$?
[ "$rc" = 0 ] && [ "$out" = "$msg" ] && ok "a multi-line, non-English reply comes back exactly, under a C locale" || bad "multi-line reply: exit $rc: [$out]"

echo "== a long paste: the hook's prompt is wrapped; a wrong wrapper does not match"
long=$(python3 -c 'print("\n".join("filler line %d of a long pasted block" % i for i in range(1,80)) + "\nNow count from 1 to 25, one number per line, and nothing else.")')
python3 -I -c 'import json,sys; ups=[json.loads(l) for l in open(sys.argv[1]) if l.strip()]; sys.stdout.write(json.dumps(ups[2]))' "$fx/UserPromptSubmit.jsonl" > "$t/long-ups.json"
grep -q '<pasted_content id=' "$t/long-ups.json" && ok "the captured long paste is wrapped in a pasted_content tag pair" || bad "no wrapper in the capture"
fire r1 "$long" "$(cat "$t/long-ups.json")"
hook r1 Stop "$(stop_json 'LONGREPLY')"; rs reply r1
[ "$rc" = 0 ] && [ "$out" = LONGREPLY ] && ok "the captured, wrapped long paste matches the text sent" || bad "long paste: exit $rc: [$out] $err"
bad_wrap=$(python3 -I -c 'import sys; sys.stdout.write("\n\n<pasted_content id=\"aaaa\">\n" + sys.argv[1] + "\n</pasted_content id=\"bbbb\">\n")' "$long"; printf x); bad_wrap=${bad_wrap%x}   # the x keeps the final newline $( ) would drop
turn r1 "$long" "$bad_wrap"; hook r1 Stop "$(stop_json 'NOPE')"; rs reply r1
[ "$rc" = 8 ] && [ -z "$out" ] && ok "a wrapper whose two ids differ: exit 8, nothing printed" || bad "differing ids: exit $rc: [$out]"
turn r1 "$long" "x $long"; hook r1 Stop "$(stop_json 'NOPE')"; rs reply r1
[ "$rc" = 8 ] && ok "any other shape: exit 8" || bad "other shape: exit $rc: [$out]"

echo "== a reply is never an earlier message's"
turn r1 "Message one."; hook r1 Stop "$(stop_json 'R1')"
rs send r1 "Message two, whose turn never starts."
rs reply r1
[ "$rc" = 8 ] && [ -z "$out" ] && grep -q 'no reply to the last message sent' <<<"$err" && ok "a newer message with no turn yet: exit 8, not the older reply" || bad "newer message: exit $rc: [$out] $err"
[ ! -e "$S/r1.reply" ] && ok "sending removed the saved reply" || bad "the old reply is still saved"
turn r1 "x  y"; hook r1 Stop "$(stop_json 'SPACES')"
turn r1 "x  y" "x y"; hook r1 Stop "$(stop_json 'SPACES')"; rs reply r1
[ "$rc" = 8 ] && ok "prompts that differ only in the spaces inside do not match" || bad "inner spaces: exit $rc: [$out]"
turn r1 "A message."; hook r1 Stop "$(stop_json 'FIRST')"
rs send r1 "/status"; rs reply r1
[ "$rc" = 8 ] && ok "a slash command sent after a prompt: exit 8" || bad "slash after prompt: exit $rc: [$out]"
turn r1 "A message."; echo "$(date +%s) Interrupted" >> "$S/r1.events"; rs reply r1
[ "$rc" = 8 ] && ok "an interrupted turn (no Stop): exit 8" || bad "interrupted: exit $rc: [$out]"

echo "== not idle: nothing on stdout, idle's word on stderr, idle's code"
turn r1 "Another message."
rs reply r1; [ "$rc" = 1 ] && [ -z "$out" ] && [ "$err" = busy ] && ok "a running turn: busy, exit 1" || bad "busy: exit $rc: [$out] [$err]"

rs start p1 run --mode default --no-remote-control; turn p1 "A prompt that reaches a permission dialog."; echo "$(date +%s) Permission" >> "$S/p1.events"
printf '\n Do you want to proceed?\n \xe2\x9d\xaf 1. Yes\n   2. No\n Esc to cancel\n' > "$(tmux -u display -p -t =rs-p1: '#{pane_tty}')"   # the dialog, drawn on the pane's own terminal
rs reply p1; [ "$rc" = 2 ] && [ -z "$out" ] && [ "$err" = permission ] && ok "waiting for permission: exit 2, nothing on stdout" || bad "permission: exit $rc: [$out] [$err]"
rs stop p1
rs start d1 run --mode default --no-remote-control; turn d1 "A prompt."; hook d1 Stop "$(stop_json 'DONE')"
bar=$(printf '─%.0s' $(seq 1 40)); printf '\033[2J\033[H%s\n❯ unsent words\n%s\n  ⏸ manual mode on\n' "$bar" "$bar" > "$(tmux -u display -p -t =rs-d1: '#{pane_tty}')"   # a draft in the box
rs reply d1; [ "$rc" = 6 ] && [ -z "$out" ] && ok "a draft in the box: exit 6 (typed), nothing on stdout" || bad "draft: exit $rc: [$out] [$err]"
rs stop d1
echo "== more prompts that never get a reply"
turn r1 "First of two."; rs send r1 "Second of two, queued in the same turn." 2>/dev/null; hook r1 Stop "$(stop_json 'FIRST-REPLY')"; rs reply r1
[ "$rc" = 8 ] && [ -z "$out" ] && ok "two prompts in one turn: the reply to the first is not the second's (exit 8)" || bad "queued: exit $rc: [$out]"
turn r1 "A prompt."; hook r1 Stop "$(stop_json 'OK')"; : > "$S/r1.drop-enter"; rs send r1 "Lost its Enter." 2>/dev/null; rm -f "$S/r1.drop-enter"; rs reply r1
[ "$rc" = 8 ] && [ -z "$out" ] && ok "a prompt that lost its Enter: exit 8, not the earlier reply" || bad "lost Enter: exit $rc: [$out]"
echo "== the fingerprint trims the ends and joins line endings"
turn r1 "Msg." "Msg.
"; hook r1 Stop "$(stop_json 'TRIM')"; rs reply r1
[ "$rc" = 0 ] && [ "$out" = TRIM ] && ok "a trailing newline in what the hook saw still matches" || bad "trim: exit $rc: [$out]"
turn r1 $'Line1\nLine2' $'Line1\r\nLine2'; hook r1 Stop "$(stop_json 'CRLF')"; rs reply r1
[ "$rc" = 0 ] && [ "$out" = CRLF ] && ok "a CRLF prompt matches the same text with newlines" || bad "crlf: exit $rc: [$out]"
echo "== escape characters never reach stdout"
turn r1 "Say something odd."; hook r1 Stop "$(stop_json $'bell\a esc\033[31mred\033[0m end')"
rs reply r1
[ "$rc" = 0 ] && ! grep -q $'\033' <<<"$out" && ! grep -q $'\a' <<<"$out" && [ "$out" = "bell esc[31mred[0m end" ] && ok "control characters dropped, the rest kept" || bad "escapes: exit $rc: $(printf %q "$out")"

echo "== the hook never fails the session"
turn r1 "Garbage next."
printf 'not json' | RS_EVENTS=$S/r1.events "$S/reply-hook.sh" UserPromptSubmit; [ ! -e "$S/r1.turn" ] && ok "unreadable prompt input: no turn is saved" || bad "a turn was saved from garbage"
printf 'not json' | RS_EVENTS=$S/r1.events "$S/reply-hook.sh" Stop; hrc=$?
[ "$hrc" = 0 ] && ok "unreadable input: the hook exits 0" || bad "hook exit $hrc"
rs reply r1; [ "$rc" = 8 ] && ok "reply: exit 8" || bad "after garbage: exit $rc: [$out]"
turn r1 "Compaction."; hook r1 SessionStart '{"source":"compact"}'; [ -e "$S/r1.turn" ] && ok "SessionStart (compact) keeps the turn" || bad "compact removed the turn"
hook r1 SessionStart 'garbage'; [ -e "$S/r1.turn" ] && ok "SessionStart with unreadable input keeps it too" || bad "unreadable removed the turn"
hook r1 SessionStart '{"source":"clear"}'; [ ! -e "$S/r1.turn" ] && ok "SessionStart (clear) removes it" || bad "clear kept the turn"
chmod 500 "$S"; hook r1 UserPromptSubmit "$(ups_json x)"; hrc=$?; chmod 700 "$S"
[ "$hrc" = 0 ] && ok "a hook with an unwritable folder exits 0" || bad "unwritable hook exit $hrc"
turn r1 "Unwritable."; mkdir "$S/r1.reply"; hook r1 Stop "$(stop_json 'LOST')"; hrc=$?; rmdir "$S/r1.reply"
[ "$hrc" = 0 ] && ok "a hook that cannot write its reply file exits 0" || bad "hook exit $hrc"
rs reply r1; [ "$rc" = 8 ] && [ -z "$out" ] && ok "a hook that cannot write: no reply is printed (exit 8)" || bad "unwritable: exit $rc: [$out]"

echo "== a reply is saved only for a turn the hook saw"
rs start q1 run --mode default --no-remote-control; hook q1 Stop "$(stop_json 'NO-TURN-SEEN')"
[ ! -e "$S/q1.reply" ] && ok "a Stop with no saved turn saves no reply" || bad "a reply was saved with no turn"
turn q1 "Round one."; hook q1 Stop "$(stop_json 'ONE')"; [ -e "$S/q1.reply" ] || bad "no reply saved for round one"
hook q1 UserPromptSubmit "$(ups_json 'Round two.')"
[ ! -e "$S/q1.reply" ] && ok "a new prompt drops the saved reply at once" || bad "the old reply stayed after a new prompt"
echo "== an older stop and start leave this version's files behind: nothing carries over"
turn q1 "Round three."; hook q1 Stop "$(stop_json 'THREE')"; cp "$S/q1.asked" "$S/keep.asked"; cp "$S/q1.turn" "$S/keep.turn"; cp "$S/q1.reply" "$S/keep.reply"
rs stop q1; rs start q1 run --mode default --no-remote-control
cp "$S/keep.asked" "$S/q1.asked"; cp "$S/keep.turn" "$S/q1.turn"; cp "$S/keep.reply" "$S/q1.reply"
rs reply q1; [ "$rc" = 8 ] && [ -z "$out" ] && ok "the old session's three records beside a new session of the name: exit 8" || bad "reused name: exit $rc: [$out]"
rs stop q1
echo "== files go with stop and with a new start; names of an older version stay"
turn r1 "Before stop."; hook r1 Stop "$(stop_json 'X')"
[ -n "$(files r1)" ] && ok "records exist: $(files r1)" || bad "no records"
rs stop r1; [ -z "$(files r1)" ] && ok "stop removes them" || bad "left after stop: $(files r1)"
printf '#!/bin/bash\n# an older version'"'"'s hook\n' > "$S/hook.sh"; echo '{"older":true}' > "$S/hooks.json"
rs start r1 run --mode default --no-remote-control; rs reply r1
[ "$rc" = 8 ] && [ -z "$out" ] && ok "a new start of the name: exit 8, nothing carried over" || bad "after restart: exit $rc: [$out]"
turn r1 "After an older start."; hook r1 Stop "$(stop_json 'STILL-SAVED')"; rs reply r1
if [ "$rc" = 0 ] && [ "$out" = STILL-SAVED ] && grep -qE 'the reply to the message sent 20[0-9]{2}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z \(([0-9]+s|[0-9]+ min) ago\)$' <<<"$err" && [ "$(sed -n 's/^.*sent \([^ ]*\) (.*$/\1/p' <<<"$err")" = "$(sed -n 3p "$S/r1.asked")" ]; then
  ok "with an older version's hook files beside it, this session's reply is saved and dated to the second"
else bad "after an older start: exit $rc: [$out] $err"; fi
grep -q 'older' "$S/hook.sh" && grep -q older "$S/hooks.json" && ok "an older version's hook.sh and hooks.json are left as they were" || bad "the older files were touched"

echo "== refusals"
rs reply nosuch; [ "$rc" = 4 ] && ok "a session that isn't there: idle's missing (4)" || bad "missing: exit $rc: $out $err"
printf 'id https://claude.ai/code/x %s\n' "$HOME/runs" > "$S/cl.cloud"
rs reply cl; [ "$rc" = 5 ] && grep -q 'started without --replies' <<<"$err" && grep -q 'https://claude.ai/code/x' <<<"$err" && ok "a cloud session started without --replies: exit 5, that said, and its page" || bad "cloud: exit $rc: $err"
rs reply; [ "$rc" = 64 ] && ok "no name: usage (64)" || bad "usage: exit $rc"
rs_summary
