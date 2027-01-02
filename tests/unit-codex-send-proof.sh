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
# The queued proof: a new, whole block whose last entry is like ours, read against the screen before Tab.
new=$root/tests/fixtures-codex/0.179.0
facts() { codex_screen --queue <<<"$1"; }
queued() { # <label> <message> <before screen> <after screen> <want> [before size] [after size]
  local rc=0
  codex_queued "$2" "$(facts "$3")" "$(facts "$4")" "${6-200x50}" "${7-200x50}" || rc=$?
  if [ "$rc" = "$5" ]; then ok "$1: $5"; else bad "$1: wanted $5, got $rc"; fi
}
hint=$(cat "$new/hint-200.screen")
one=$(cat "$new/queued-200.screen")
queued 'a new entry' 'say tab-one' "$hint" "$one" 0
queued 'an entry that was already there' 'say tab-one' "$one" "$one" 1
for key in '⇧←' 'ctrl+e'; do
  keyed=${one//shift+←/$key}
  if [ "$(facts "$keyed")" = "$(facts "$one")" ]; then ok "queue facts with $key are as with shift+←"
  else bad "queue facts with $key: $(facts "$keyed")"; fi
  queued "a new entry, hint $key" 'say tab-one' "$hint" "$keyed" 0
done
# A row that only looks like the hint, with no block header above it, proves nothing, before the Tab or after it.
for key in '-' '⇧←'; do
  bare=$(grep -v 'Queued follow-up inputs' <<<"${one//shift+←/$key}")
  if [[ $(facts "$bare") == '0 1 1 0 2 '* ]]; then ok "no header, hint $key: a cut block"
  else bad "no header, hint $key: $(facts "$bare")"; fi
  queued "no header after Tab, hint $key" 'say tab-one' "$hint" "$bare" 1
  queued "no header before Tab, hint $key" 'say tab-one' "$bare" "$one" 1
done
queued 'another last entry' 'say something else' "$hint" "$one" 1
queued 'pane size changed' 'say tab-one' "$hint" "$one" 1 200x50 190x50
queued 'pane size unreadable' 'say tab-one' "$hint" "$one" 1 '' ''
queued 'block cut after Tab' 'say tab-one' "$hint" "$(grep -v 'Queued follow-up inputs' <<<"$one")" 1
queued 'block cut before Tab' 'say tab-one' "$(grep -v 'Queued follow-up inputs' <<<"$one")" "$one" 1
queued 'something else inside the block' 'say tab-one' "$hint" "${one/  ↳ say tab-one/$'  ↳ say tab-one\n• an answer\n  ↳ say tab-one'}" 1
rule='────────────────────────────────────────'
blank=$(printf '%s\n' '' "$rule" '› say tab-one' "$rule" '  GPT-6-Luna low · ~/demo' '  tab to queue message')
queued 'only a blank row above the box before Tab' 'say tab-one' "$blank" "$one" 1
queued 'no rule in view' 'say tab-one' "$hint" "$(grep -v '^──' <<<"$one")" 1
later=$(printf '%s\n' '• Queued follow-up inputs' '  ↳ first' '    ↳ x' '    shift+← edit last queued message' '' "$rule" '› Ask Codex to do anything' "$rule" '  GPT-6-Luna low · ~/demo')
queued 'a later line that looks like an entry is not one' $'first\n↳ x' "$hint" "$later" 0
long="LONGPASTE $(printf 'w%s ' {0..1499})END"
for name in long-queued-200 draft-queued-200; do
  frame_=$(cat "$new/$name.screen")
  # multi-queued shows the same block without the long entry.
  got=$(facts "$frame_" | tail -n 1)
  if [[ $got == LONGPASTE* ]]; then ok "the long entry is read ($name)"; else bad "no long entry in $name"; fi
    queued "real long entry is like ours ($name)" "$long" "$hint" "$frame_" 0
    row=$(grep '^  ↳ LONGPASTE' <<<"$frame_")
    short=${frame_/"$row"/"  ↳ ${long:0:150}"}
    short=${short%%$'\n    w'*}$'\n    shift+← edit last queued message'$'\n\n'"$(tail -n 5 <<<"$frame_")"
    queued "a shorter entry that only starts like ours ($name)" "$long" "$hint" "$short" 1
done
# Runs of spaces and tabs in the first line are one space on both sides: the screen draws a tab as spaces.
tab=$'say a\tb'
proof 'a tab drawn as one space' "$tab" "$ready" "$(frame $'› say a b\n• answer')" 0
proof 'a tab drawn as several spaces' "$tab" "$ready" "$(frame $'› say a   b\n• answer')" 0
proof 'a tab line with other words' "$tab" "$ready" "$(frame $'› say a c\n• answer')" 1
proof 'the matching row was there before the Enter' "$tab" "$(frame $'› say a b\n• answer')" "$(frame $'› say a b\n• answer')" 1
proof 'spaces are folded, not dropped' 'a b' "$ready" "$(frame $'› ab\n• answer')" 1
proof 'a row short of the edge although the next word fits' $'say\ta b' "$ready" "$(frame $'› say a\n• answer')" 1
wide="› a$(printf '%48s' '')b"
# cut inside a word, so no next word can decide: only the drawn width can
proof 'a cut row is measured as drawn, before the fold' 'a bmore' "$ready" "$(frame "$wide"$'\n• answer')" 0 52x50 52x50
proof 'a drawn space our line does not have is no match' 'ab' "$ready" "$(frame $'› a b\n• answer')" 1
proof 'the next word is measured against the row as drawn' 'a b more' "$ready" "$(frame "› a$(printf '%44s' '')b"$'\n• answer')" 0 52x50 52x50
forty=$(printf 'a%.0s' {1..40})
proof 'a tab sits where the row is cut' "$forty"$'\tbbbbbb' "$ready" "$(frame "› $forty"$'\n  bbbbbb\n• answer')" 0 52x50 52x50
proof 'a short row before a tab that had room' $'say a\tb' "$ready" "$(frame $'› say a\n• answer')" 1
row() { local r="  ↳ $1"; printf '%s' "${one/  ↳ say tab-one/$r}"; }
queued 'a queued tab line' "$tab" "$hint" "$(row 'say a   b')" 0
queued 'one more entry after an older one like it' "$tab" "$(row 'say a b')" "$(row $'say a b\n  ↳ say a b')" 0
queued 'an unchanged queue that already matched' "$tab" "$(row 'say a b')" "$(row 'say a b')" 1
queued 'an unchanged entry redrawn with fewer spaces' "$tab" "$(row 'say a   b')" "$(row 'say a b')" 1
rs_summary
