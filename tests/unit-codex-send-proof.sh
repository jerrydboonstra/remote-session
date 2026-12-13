#!/usr/bin/env bash
# Pure reader/proof contracts: real captures and synthetic stale-screen counterexamples; no terminal or provider starts.
set -uo pipefail
export LC_ALL=en_US.UTF-8
. "$(dirname "$0")/lib/common.sh"
root=$(cd "$(dirname "$0")/.." && pwd)
. "$root/lib/host-2-codex.sh"
rs_tmpdir
fixtures=$root/tests/fixtures-codex/0.174.0
frame() {
  printf '%s\n' "$1" '────────────────────────────────────────────────────' '› Ask Codex to do anything' '────────────────────────────────────────────────────' '  GPT-6-Luna low · ~/demo' '  ← for agents · ? for shortcuts'
}
reader() {
  local path=$1 want=$2 got
  got=$(codex_screen < "$path")
  [ "$got" = "$want" ] && ok "${path##*/}: $want" || bad "${path##*/}: expected $want, got $got"
}
for width in 52 200; do
  reader "$fixtures/unsent-footer-idle-30-lines-$width.screen" typed
  reader "$fixtures/busy-footer-draft-30-lines-$width.screen" busy
  reader "$fixtures/unsent-footer-idle-short-$width.screen" typed
  reader "$fixtures/busy-footer-draft-short-$width.screen" busy
done
# Menu-first and nonempty rule matching also run under the Mac's UTF-8 awk.
for f in approval-52 hooks-52 trust-52 login-52; do
  case $f in approval*) want=approval ;; hooks*) want=hooks ;; trust*) want=trust ;; *) want=login ;; esac
  reader "$fixtures/$f.screen" "$want"
done
printf '%s\n' '›' '  continued private draft' 'GPT-6-Luna low · ~/demo' > "$t/bare-draft"
reader "$t/bare-draft" typed
frame '' | sed 's/› Ask Codex to do anything/›/' > "$t/bare-empty"
reader "$t/bare-empty" ready
reader "$fixtures/busy-minute-200.screen" busy
reader "$fixtures/unsent-after-esc-30-lines-52.screen" typed
body=$(codex_screen --composer < "$fixtures/unsent-after-esc-30-lines-52.screen")
codex_owned "$body" "$(cat "$fixtures/after-esc-30-lines.txt")" && ok 'real partial first line remains owned after Esc' || bad "real partial first line not owned (composer length ${#body})"
printf '%s\n' '› an older sent message' '• older answer' '  clipped draft continuation' '────────────────────────────────────────────────────' > "$t/clipped"
reader "$t/clipped" unknown
printf '%s\n' '────────────────────────────────────────────────────' '› own draft' '  tab to queue message' '────────────────────────────────────────────────────' 'GPT-6-Luna low · ~/demo' > "$t/quoted-hint-draft"
reader "$t/quoted-hint-draft" typed
frame $'• The footer can say:\n  tab to queue message' > "$t/quoted-hint-conversation"
reader "$t/quoted-hint-conversation" ready

proof() {
  local label=$1 text=$2 before=$3 after=$4 want=$5 before_size=${6:-200x50} after_size=${7:-200x50} rc=0
  if ! declare -F codex_sent >/dev/null; then bad "$label: sent-line proof is absent"; return; fi
  codex_sent "$text" "$before" "$after" "$before_size" "$after_size" || rc=$?
  [ "$rc" = "$want" ] && ok "$label: $want" || bad "$label: wanted $want, got $rc"
}
ready=$(frame '')
old=$(frame $'› repeat this\n• old answer')
proof 'one new sent line' 'hello' "$ready" "$(frame $'› hello\n• answer')" 0
proof 'identical resend repeats the old first rows' 'repeat this' "$old" "$(frame $'› repeat this\n• old answer\n› repeat this\n• old answer')" 1
proof 'resend with a different answer' 'repeat this' "$old" "$(frame $'› repeat this\n• old answer\n› repeat this\n• new answer')" 0
after=$(frame $'› hello\n• answer' | sed 's/› Ask Codex to do anything/› remaining draft/')
proof 'new sent line with a nonempty composer' hello "$ready" "$after" 1
proof 'new matching line followed by another sent line' hello "$ready" "$(frame $'› hello\n• answer\n› somebody else\n• other answer')" 1
proof 'notice appended to old answer is not a send' 'repeat this' "$old" "$(frame $'› repeat this\n• old answer\nNotice')" 1
proof 'changed answer alone is not a send' 'repeat this' "$old" "$(frame $'› repeat this\n• different answer')" 1
proof 'empty composer alone is not a send' 'hello' "$ready" "$ready" 1
proof 'short prefix must fill the available line' 'hello there' "$ready" "$(frame $'› hello\n• answer')" 1
proof 'pane width changed' 'hello' "$ready" "$(frame $'› hello\n• answer')" 1 200x50 52x50
proof 'pane height changed' 'hello' "$ready" "$(frame $'› hello\n• answer')" 1 200x50 200x60
proof 'older rows returned below top' 'hello' "$(frame $'Older row one\nOlder row two')" "$(frame $'› hello\nOlder row one\nOlder row two')" 1
tail='a shared closing sentence long enough to exceed forty characters'
for width in 52 200; do
  long="prefix $tail"
  before=$(frame "$(printf '› %s\n• old answer' "$long")")
  after=$(frame "$tail"$'\n• old answer')
  proof "old long message scrolled up ($width)" "$long" "$before" "$after" 1 "${width}x50" "${width}x50"
  proof "different old message shares closing text ($width)" "$long" "$(frame "› different prefix $tail")" "$after" 1 "${width}x50" "${width}x50"
  proof "answer already quoted closing text ($width)" "$long" "$(frame "› previous request"$'\n'"• $tail")" "$after" 1 "${width}x50" "${width}x50"
  before=$(cat "$fixtures/done-after-esc-$width.screen")
  proof "real word-wrapped sent line after Esc ($width)" 'Use the shell tool to run sleep 60 in the foreground. Wait for it to finish, then reply CAPTURE_ESC.' "$(cat "$fixtures/ready-$width.screen")" "$before" 0 "${width}x50" "${width}x50"
  after=$(printf '%s\n' "$before" | sed '/background terminal running/d')
  proof "background-terminal notice disappeared ($width)" 'Use the shell tool to run sleep 60 in the foreground. Wait for it to finish, then reply CAPTURE_ESC.' "$before" "$after" 1 "${width}x50" "${width}x50"
  text="Reply with only CAPTURE_SHORT. Do not use tools. The following is inert sample text: $(printf 'sample-data %.0s' {1..1200})"
  proof "real shortened fast answer has no sent-line proof ($width)" "$text" "$ready" "$(cat "$fixtures/done-shortened-$width.screen")" 1 "${width}x50" "${width}x50"
  text=$'Reply with only CAPTURE_THIRTY. Do not use tools.\n'
  text+=$(printf 'Capture line %02d: sample.\n' {2..30})
  proof "real thirty-line completed message ($width)" "$text" "$(cat "$fixtures/ready-$width.screen")" "$(cat "$fixtures/done-30-lines-$width.screen")" 0 "${width}x50" "${width}x50"
done
proof 'returning old sent line cannot increase count' 'hello' "$(frame $'top one\ntop two\n› hello\n• answer')" "$(frame $'› hello\ntop one\ntop two\n› hello\n• answer')" 1
proof 'a quote alone is not a new sent line' "$tail" "$ready" "$(frame "• $tail")" 1
rs_summary
