#!/usr/bin/env bash
# unit-local-args.sh: what the local side refuses before any ssh, what its usage and header say, and two checks of
# the script's text (it names no model but preflight's Haiku, and it reads the record live.sh writes). No host, no
# tmux, no network: the host is a name that never resolves, and every check here is one the script must
# answer without reaching it. Usage: tests/unit-local-args.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
here=$(cd "$(dirname "$0")/.." && pwd)
RS=$here/bin/remote-session
. "$here/tests/lib/host-body.sh"
all=$(rs_all_text "$here")   # the entry and the host files: the script text, wherever a part of it now lives
rs_tmpdir
unset REMOTE_SESSION_MODEL; export REMOTE_SESSION_HOST=no-such-host.invalid XDG_CONFIG_HOME=$t/xdg
rs() { out=$("$RS" "$@" 2>&1); rc=$?; }

echo "== a flag with no value is a usage error (64) with the usage text, before any ssh"
# these read \$2 or \${3:?} unchecked, and exited 1 under set -u
for args in "preflight --model" "preflight --home" "start n d --mode" "start n d --permission-mode" "start n d --model" "screen n --lines"; do
  # shellcheck disable=SC2086
  rs $args
  [ "$rc" = 64 ] && grep -q 'remote-session preflight' <<<"$out" && ok "$args: 64, with the usage" || bad "$args: exit $rc: $(tail -c 300 <<<"$out")"
done

echo "== a start with no --mode is refused (64) before anything is made"
mkdir -p "$t/work" "$t/home" "$t/tmux"   # a throwaway tmux dir, in case a start ever got that far
out=$(HOME=$t/home TMUX_TMPDIR=$t/tmux REMOTE_SESSION_HOST=local REMOTE_SESSION_RUNS=$t/work "$RS" start nomode sub 2>&1); rc=$?
[ "$rc" = 64 ] && grep -q -- '--mode is required' <<<"$out" && [ ! -e "$t/work/sub" ] && [ ! -e "$t/home/.local/state/remote-session/nomode.events" ] \
  && ok "64, saying --mode is required; no run folder, no events file" || bad "no --mode: exit $rc: $out; $(ls -R "$t/work" "$t/home" 2>/dev/null | tr '\n' ' ')"

echo "== --label is 1 to 80 bytes in any locale"
# ${#2} counted characters under UTF-8, so 41 middle dots (82 bytes) passed there and failed under C
dots=$(printf '·%.0s' $(seq 41))
for loc in C C.UTF-8; do
  out=$(LC_ALL=$loc "$RS" cloud p probe --model opus --label "$dots" x 2>&1); rc=$?
  [ "$rc" = 64 ] && grep -q '1 to 80 bytes' <<<"$out" && ok "41 middle dots (82 bytes) refused under LC_ALL=$loc" || bad "LC_ALL=$loc: exit $rc: $out"
done

echo "== capabilities, answered with no host"
out=$(env -u REMOTE_SESSION_HOST XDG_CONFIG_HOME=$t/noconf "$RS" capabilities 2>&1); rc=$?
# shellcheck disable=SC2015  # `&& ok || bad`, as in this folder
[ "$rc" = 0 ] && [ "$out" = "$(printf 'advisor\nagent\nclear\nclear-save\ncli-codex\ncloud-replies\ncodex-idle\ncodex-send\ncodex-send-busy\ncodex-no-tools\ncodex-preflight\nlogin\nplugin-dir\nrc\nrc-state\nreload\nreply\nresume\nscreen-ghost\nsecret\nsettings\nstart-left\nstart-names\nusage\nversion')" ] && ok "lists advisor, agent, clear, clear-save, plugin-dir, rc, rc-state, reload, resume, screen-ghost, secret, settings, start-left, start-names and version, one per line, with no host set" || bad "capabilities: exit $rc: $out"
rs capabilities extra
[ "$rc" = 64 ] && ok "takes no arguments (64)" || bad "capabilities extra: exit $rc: $out"

echo "== rc <name> state takes no further argument, refused before any host"
for extra in "x" "--title T"; do
  rs rc sx state $extra
  [ "$rc" = 64 ] && ok "rc state $extra is a usage error (64)" || bad "rc state $extra: exit $rc: $out"
done

echo "== approve with an empty --expect is refused, not approved unchecked"
rs approve sx --expect ""
[ "$rc" = 64 ] && ok "approve --expect '' is a usage error (64), before any host" || bad "approve --expect '': exit $rc: $out"

echo "== --advisor refusals, before any host"
for v in "-x" "a b" ""; do
  rs start badadv run --mode default --no-remote-control --advisor "$v"
  [ "$rc" = 64 ] && grep -q -- "--advisor takes an alias or a model id: '$v'" <<<"$out" && ok "--advisor '$v' is refused by the parser (64), before any host" || bad "--advisor '$v': exit $rc: $out"
done
echo "== preflight --model is checked like start's, before any host"
# shellcheck disable=SC2016  # '$(id)' must stay literal: a command substitution the parser has to refuse
for v in "-x" "a b" "opus;x" '$(id)'; do
  rs preflight --model "$v"
  if [ "$rc" = 64 ] && grep -q -- "--model takes an alias or a model id: '$v'" <<<"$out"; then
    ok "preflight --model '$v' is refused by the parser (64), before any host"
  else
    bad "preflight --model '$v': exit $rc: $out"
  fi
done
# a valid value would reach ssh, which a unit test must not run: check instead that preflight uses start's own pattern
# (one that takes an alias, a full id and an id with a [1m] suffix) rather than a copy of its own
# shellcheck disable=SC2016  # the pattern is copied from the code and must stay literal
pat='[[ $2 =~ ^[A-Za-z0-9][A-Za-z0-9._:-]*(\[[A-Za-z0-9]+\])?$ ]]'
n=$(grep -cF -- "$pat" <<<"$all")
if [ "$n" -ge 4 ]; then
  ok "preflight --model uses the same pattern as start's --model, --advisor and cloud's --model ($n uses)"
else
  bad "the model pattern is used $n times, want at least 4 (start, --advisor, cloud, preflight)"
fi
rs cloud cl run --model opus --advisor opus "hi"
[ "$rc" = 64 ] && grep -q "a cloud session cannot take an advisor" <<<"$out" && ok "cloud refuses --advisor (64), saying why" || bad "cloud --advisor: exit $rc: $out"

echo "== cloud: the caller checks --model before any ssh"
"$RS" cloud p probe x >/dev/null 2>&1; rc=$?
[ "$rc" = 64 ] && ok "no --model is a usage error" || bad "no --model exit $rc (want 64)"
# the argument is refused before anything runs, so /tmp/rs-pwned is never made: a literal here, not a path the test creates
"$RS" cloud p probe --model 'opus; touch /tmp/rs-pwned' x >/dev/null 2>&1; rc=$?
[ "$rc" = 64 ] && ok "a --model with shell characters is a usage error" || bad "bad --model exit $rc (want 64)"

echo "== cloud: a never-github that can't be read is a refusal (5) before any ssh, not an empty list"
mkdir -p "$XDG_CONFIG_HOME/remote-session/never-github"   # a folder where the file goes
rs cloud p probe --model opus x
[ "$rc" = 5 ] && grep -q "can't read .*never-github" <<<"$out" && ! grep -q 'no-such-host' <<<"$out" && ok "a folder: 5, saying so, not sent" || bad "folder: exit $rc: $out"
rmdir "$XDG_CONFIG_HOME/remote-session/never-github"
ln -s "$t/nowhere" "$XDG_CONFIG_HOME/remote-session/never-github"
rs cloud p probe --model opus x
[ "$rc" = 5 ] && grep -q "can't read .*never-github" <<<"$out" && ok "a link to nothing: 5" || bad "dangling link: exit $rc: $out"
rm "$XDG_CONFIG_HOME/remote-session/never-github"
ln -s /dev/null "$XDG_CONFIG_HOME/remote-session/never-github"   # reads as empty, but is not a file
rs cloud p probe --model opus x
[ "$rc" = 5 ] && grep -q "can't read .*never-github" <<<"$out" && ok "a link to /dev/null: 5" || bad "link to /dev/null: exit $rc: $out"
rm "$XDG_CONFIG_HOME/remote-session/never-github"
# mode 000 is readable to root anyway, so that case is checked only as another user
if [ "$(id -u)" != 0 ]; then
  echo acme/payroll > "$XDG_CONFIG_HOME/remote-session/never-github"; chmod 000 "$XDG_CONFIG_HOME/remote-session/never-github"
  rs cloud p probe --model opus x
  [ "$rc" = 5 ] && grep -q "can't read .*never-github" <<<"$out" && ok "mode 000: 5" || bad "mode 000: exit $rc: $out"
  rm -f "$XDG_CONFIG_HOME/remote-session/never-github"
fi

echo "== the host file is read from \$XDG_CONFIG_HOME, and no host is a refusal here (64)"
out=$(env -u REMOTE_SESSION_HOST "$RS" list 2>&1); rc=$?
[ "$rc" = 64 ] && grep -qF "$XDG_CONFIG_HOME/remote-session/host" <<<"$out" && ok "no host: 64, naming \$XDG_CONFIG_HOME's file" || bad "no host: exit $rc: $out"
head=$(head -75 "$RS")
grep -q '64 for usage or a bad argument, refused here' <<<"$head" && grep -qF '$XDG_CONFIG_HOME/remote-session/host' <<<"$head" \
  && ok "the header says 64 for a refusal here and names \$XDG_CONFIG_HOME" || bad "header: exit codes or config wording"
out=$("$RS" nosuchcommand 2>&1); rc=$?
[ "$rc" = 64 ] && grep -q '^ *remote-session preflight' <<<"$out" && grep -q '^ *remote-session cloud' <<<"$out" && ok "a command it doesn't know prints the whole synopsis (64)" || bad "bad command: exit $rc: $out"

echo "== no function in the script takes the name of a command it runs"
# a function named paste once shadowed paste(1) in the --allow list, which then came out empty
fns=$(grep -oE '^(function +)?[a-z_][a-z0-9_]* *\(\) *\{' <<<"$all" | sed 's/^function *//' | tr -d '(){ ' | sort -u)
used="awk base64 basename cat chmod claude cut date dirname env git grep head ln mkdir mv paste printf ps python3 readlink realpath rm sed seq sleep sort ssh tail timeout tmux tr wc"
clash=$(for f in $fns; do case " $used " in (*" $f "*) echo "$f" ;; esac; done)
[ -n "$fns" ] && [ -z "$clash" ] && ok "none of its $(wc -w <<<"$fns" | tr -d ' ') functions shadows a command it runs" || bad "shadowed: ${clash:-no functions found}"

echo "== start's synopsis matches its parser"
# Read the option parser, excluding its earlier CLI-specific refusal scan; every flag it takes is named in the full synopsis, and --mode is required.
flags=$(awk '/^  start\)$/ { start = 1; next } start && /^    while / { on = 1 } /^  send\)$/ { start = on = 0 } on' <<<"$all" | grep -v 'alias: removed in step 2' | grep -oE -- '--[a-z-]+[)|]' | tr -d ')|' | sort -u)
grep -qx -- --mode <<<"$flags" && grep -qx -- --model <<<"$flags" && grep -qx -- --allow <<<"$flags" && ok "the start parser's flags are found" || bad "parser flags: $flags"
syn=$("$RS" nosuchcommand 2>&1 | awk '/^ *remote-session start / { on = 1; print; next } /^ *remote-session / { on = 0 } on' | tr '\n' ' ')
if grep -qE -- '\[--mode( |\||\])' <<<"$syn" || ! grep -q -- '--mode P' <<<"$syn"; then bad "--mode shown as optional: $syn"; else ok "--mode is not shown as optional"; fi
missing=$(while read -r f; do grep -q -- "$f" <<<"$syn" || echo "$f"; done <<<"$flags")
[ -z "$missing" ] && ok "every flag start takes is in its synopsis" || bad "not in the synopsis: $(tr '\n' ' ' <<<"$missing"): $syn"
# the skill's own synopsis is read by the agents that use it, so it names the same flags (the aliases --permission-mode and
# --no-remote-control are the header's footnote, not the skill's)
skill_syn=$(awk '/^remote-session start / { on = 1; print; next } /^remote-session / { on = 0 } on' "$here/skills/remote-session/SKILL.md" | tr '\n' ' ')
missing=$(while read -r f; do case $f in (--permission-mode|--no-remote-control) continue ;; esac; grep -q -- "$f" <<<"$skill_syn" || echo "$f"; done <<<"$flags")
[ -n "$skill_syn" ] && [ -z "$missing" ] && ok "every flag start takes is in the skill's synopsis" || bad "not in SKILL.md's synopsis: $(tr '\n' ' ' <<<"$missing"): $skill_syn"

echo "== the skill covers every command, and says approve only answers a prompt the owner said yes to"
skill=$here/skills/remote-session/SKILL.md
missing=$(for c in preflight start send idle approve deny screen stop list cloud; do
  grep -q "^#   remote-session $c" "$RS" || echo "$c (not in the header)"; grep -q "remote-session $c" "$skill" || echo "$c"; done)
[ -z "$missing" ] && ok "every command in the script's header is in the skill" || bad "missing: $(tr '\n' ' ' <<<"$missing")"
grep -q '^#   remote-session approve .*answer "1\. Yes" to a prompt the owner said yes to' "$RS" && ok "the header's approve line says so" || bad "header approve line: $(grep '^#   remote-session approve' "$RS")"
flat=$(tr '\n' ' ' < "$skill" | tr -s ' ')
grep -q 'Approve only what the owner said yes to in this conversation: that prompt, or that exact action' <<<"$flat" \
  && grep -q 'show the owner what the session wants to run and wait for the answer' <<<"$flat" && ok "the skill says approve only what the owner said yes to, else ask" || bad "skill approve rule"
grep -q 'You may deny without asking the owner' <<<"$flat" && ok "the skill says deny needs no owner" || bad "skill deny line"
grep -q '`bypassPermissions` (the last only when the owner asked for it)' <<<"$flat" && ok "the skill keeps bypassPermissions for when the owner asked" || bad "skill bypassPermissions"
grep -q 'A text that is itself a prefix of a slash command is completed by' <<<"$flat" && grep -q 'send. cannot tell .*/hel. as text from .*/hel. as a command' <<<"$flat" && ok "the skill says a prefix of a slash command is completed by the menu, and send can't tell" || bad "skill slash-prefix caveat"

echo "== live.sh names no fixed account home"
# a home folder spelled out in the script made the untrusted-home checks fail for the wrong reason on any other account
! grep -nE '/home/[A-Za-z0-9_.-]+/' "$here/tests/live.sh" && ok "no /home/<user>/ path in live.sh; the host's \$HOME instead" || bad "live.sh hardcodes an account's home"

echo "== the plugin is Apache-2.0: no other licence came over with another project's changes"
grep -q '"license": "Apache-2.0"' "$here/.claude-plugin/plugin.json" && ok "plugin.json says Apache-2.0" || bad "plugin.json licence"
! grep -rniE 'Mozilla Public|MPL-2' "$here" --exclude=unit-local-args.sh && ok "no MPL notice in the plugin" || bad "an MPL notice is in the plugin"

echo "== the script's one model of its own is preflight's Haiku"
# read into a variable first: under pipefail, grep -q quitting early leaves a broken pipe, and the pipeline then fails
named=$(grep -vE '^[[:space:]]*#' <<<"$all" | grep -i haiku | grep -vE '^ *(login, folder trust, the model \(one paid call, Haiku\)|model=\$\{model:-haiku\})$' || true)
[ -z "$named" ] && ok "no other line of code names Haiku, so start picks no model" || bad "the script names Haiku elsewhere: $(head -3 <<<"$named")"
[ "$(grep -c 'model=${model:-haiku}' <<<"$all")" = 1 ] && ok "preflight's default is set in one place" || bad "preflight's Haiku default is not set exactly once"

echo "== live.sh records its pass where start reads it"
grep -q 'live-passed-version' "$here/tests/live.sh" && grep -q 'live-passed-version' <<<"$all" && ok "both name the same record" || bad "live.sh or the script lacks live-passed-version"
grep -B1 -A4 'recorded: live.sh passed' "$here/tests/live.sh" >/dev/null && grep -q live-passed-version <<<"$(sed -n '/"\$fail" = 0 \]; then/,/^fi/p' "$here/tests/live.sh")" && ok "live.sh writes it only inside the no-failures branch" || bad "the record is not under the pass check"

echo "== --title and --resume refusals, before any host"
rs start t2 run --mode default --title ""
[ "$rc" = 64 ] && grep -q 'one nonempty line' <<<"$out" && ok "an empty --title is a usage error" || bad "empty title: exit $rc: $out"
rs start t2 run --mode default --title $'a\nb'
[ "$rc" = 64 ] && grep -q 'one nonempty line' <<<"$out" && ok "a two-line --title is a usage error" || bad "two-line title: exit $rc: $out"
for bad_id in "" notauuid 0b1f2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4 "0b1f2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4d;ls" "-x"; do
  rs start resu3 run --mode default --resume "$bad_id"
  [ "$rc" = 64 ] && grep -qF -- "--resume takes a session id (a uuid): '$bad_id'" <<<"$out" && ok "--resume '$bad_id' is refused by the parser (64), before any host" || bad "--resume '$bad_id': exit $rc: $out"
done
rs start resu3 run --mode default --resume
[ "$rc" = 64 ] && grep -q 'remote-session preflight' <<<"$out" && ok "--resume with no id is a usage error, with the usage" || bad "bare --resume: exit $rc: $out"

echo "== --settings and --agent refusals, before any host (64, one line naming the option)"
# the caller's settings are read here, on the machine that runs remote-session, and must be one JSON object
printf '[1,2]' > "$t/array.json"; printf '{"env":{"X_TEST":"1"}}' > "$t/good.json"
for v in 'not json' '[1]' '"str"' '' '{"a":'; do
  rs start badset run --mode default --settings "$v"
  [ "$rc" = 64 ] && grep -q -- "--settings takes a JSON object" <<<"$out" && [ "$(wc -l <<<"$out" | tr -d " ")" = 1 ] && ok "--settings '$v' is refused (64), in one line" || bad "--settings '$v': exit $rc: $out"
done
rs start badset run --mode default --settings "$t/array.json"
[ "$rc" = 64 ] && grep -q -- "--settings takes a JSON object" <<<"$out" && ok "a file holding an array is refused (64)" || bad "array file: exit $rc: $out"
rs start badset run --mode default --settings "$t/no-such.json"
[ "$rc" = 64 ] && grep -q -- "--settings takes a JSON object" <<<"$out" && ok "a missing file is refused (64)" || bad "missing file: exit $rc: $out"
for v in '{"hooks":[1]}' '{"permissions":"all"}'; do
  rs start badshape run --mode default --settings "$v"
  [ "$rc" = 64 ] && grep -q -- "hooks and permissions must each be an object" <<<"$out" && ok "--settings $v is refused (64)" || bad "--settings $v: exit $rc: $out"
done
for v in "a b" "" "-x" 'a;b'; do
  rs start badagent run --mode default --agent "$v"
  [ "$rc" = 64 ] && grep -qF -- "--agent takes a name" <<<"$out" && [ "$(wc -l <<<"$out" | tr -d " ")" = 1 ] && ok "--agent '$v' is refused (64), in one line" || bad "--agent '$v': exit $rc: $out"
done
for f in --settings --agent; do
  rs start badflag run --mode default $f
  [ "$rc" = 64 ] && grep -q 'remote-session preflight' <<<"$out" && ok "$f with no value is a usage error, with the usage" || bad "bare $f: exit $rc: $out"
done
head=$(head -75 "$RS")
grep -q 'agent (start --agent)' <<<"$head" && grep -q 'settings (start --settings)' <<<"$head" && ok "the header's capabilities line names agent and settings" || bad "header capabilities line"

echo "== start --mode and --model, and screen --lines, are checked here (64), before any ssh"
for args in "start n d --mode autoo hi" "start n d --permission-mode Auto hi" "start n d --mode auto --model x;y hi" "start n d --mode auto --model -x hi" "screen n --lines abc" "screen n --lines -3" "screen n --lines 1.5"; do
  # shellcheck disable=SC2086
  rs $args
  [ "$rc" = 64 ] && ! grep -q 'no-such-host' <<<"$out" && ok "$args: 64, not sent to the host" || bad "$args: exit $rc: $(tail -c 200 <<<"$out")"
done

rs_summary
