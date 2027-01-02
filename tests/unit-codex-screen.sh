#!/usr/bin/env bash
# Contract tests of real Codex captures and explicitly hand-made edge cases. No tmux runs.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
root=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir
[ -f "$root/lib/host-2-codex.sh" ] || { bad 'Codex screen reader is absent'; printf '%s\n' '› 1. Yes, proceed' '  2. No: command prints demo · /tmp/example' '  Press enter to confirm or esc to cancel' > "$t/approval-quoted"
check "$t/approval-quoted" approval
printf '%s\n' 'Update available · 1 to 2' '› 1. Update now' '  2. Later demo · /tmp/example' '  enter continue · esc skip' > "$t/update-quoted"
check "$t/update-quoted" update
rs_summary; exit 1; }
. "$root/lib/host-2-codex.sh"
echo '== native and npm Codex identity, without mistaking another node process for Codex'
codex_processes() { echo 100; }
ps() { case $* in *comm=*) echo "$mock_comm" ;; *args=*) echo "$mock_args" ;; esac; }
mock_comm=/opt/codex mock_args=""
codex_alive && ok 'native Codex recognized' || bad 'native Codex not recognized'
mock_comm=node mock_args='node /opt/vendor/@openai/codex/bin/codex.js'
codex_alive && ok 'npm Codex recognized' || bad 'npm Codex not recognized'
mock_args='node /opt/server.js'
codex_alive && bad 'unrelated node accepted' || ok 'unrelated node rejected'
echo '== missing Codex is refused before touching tmux'
bounded() { return 1; }
tm() { echo touched >> "$t/tmux-read"; }
fail() { printf 'refused: %s\n' "$*"; exit 5; }
canon() { echo "$1"; }; start_dir_ok() { :; }
d=/home/demo/project
got=$(codex_check demo 2>&1); rc=$?
[ "$rc" = 5 ] && [[ $got == *"codex missing from the login shell's PATH"* ]] && [ ! -e "$t/tmux-read" ] \
  && ok 'missing Codex fails before the pane' || bad "missing Codex: $rc: $got"
check() { local got; got=$(codex_screen < "$1"); [ "$got" = "$2" ] && ok "${1##*/}: $2" || bad "$1: expected $2, got $got"; }
for ver in 0.169.0 0.174.0; do
  for f in "$root/tests/fixtures-codex/$ver/"*.screen; do
    case ${f##*/} in
      unsent-30-lines-200.screen) want=busy ;;
      ready-*|done-*) want=ready ;; busy-*) want=busy ;; unsent-*) want=typed ;;
      approval-*) want=approval ;; hooks-*) want=hooks ;; login-*) want=login ;; trust-*) want=trust ;;
    esac
    check "$f" "$want"
  done
done
check "$root/tests/fixtures-codex/update-0.160.0.screen" update
retirement="$root/tests/fixtures-codex/model-retirement-0.177.4.screen"
check "$retirement" model-retirement
# Exercise the generic confirmation footer with the same two choices.
sed 's/^  enter\/esc confirm .*$/  Press enter to confirm or esc to cancel/' "$retirement" > "$t/model-retirement-menu.screen"
check "$t/model-retirement-menu.screen" model-retirement
sed -e 's/^› 1\./  1./' -e 's/^  2\./› 2./' "$retirement" > "$t/model-retirement-second-choice.screen"
check "$t/model-retirement-second-choice.screen" model-retirement
# A real approval can quote the notice in its details.
{
  sed '$d' "$retirement"
  printf '\n%s\n' '› 1. Yes, proceed' '  2. No, cancel' '  Press enter to confirm or esc to cancel'
} > "$t/approval-quoting-model-retirement.screen"
check "$t/approval-quoting-model-retirement.screen" approval
# Hand-made from the footer shape observed in rs-codex-probe-2, step 5; not a real capture.
check "$root/tests/fixtures-codex/hand-made-footer.screen" busy
# Hand-made: wrapped status and a composer quoting all misleading markers, on a normal screen.
printf '%s\n' '› 1. Yes, proceed' '  Worked for 5s' '  esc to interrupt' '  Ask Codex to do anything' \
  '  Press enter to confirm or esc to cancel' '  GPT-6-Luna low' '  · ~/demo/project' > "$t/wrapped"
check "$t/wrapped" typed
printf '%s\n' '› Ask Codex to do anything' 'not a Codex status' > "$t/unknown"
check "$t/unknown" unknown
printf '%s\n' 'Hooks need review' '  3. Trust everything' '  enter confirm · esc skip' > "$t/unsafe-hooks"
check "$t/unsafe-hooks" unknown
# Synthetic adversarial screens supplied as optional design input; none is a real capture.
cat > "$t/approval-quotes-esc-interrupt" <<'SCREEN'
› Search the scripts for the interrupt banner
• Ran rg --files scripts/

Would you like to run the following command?

  $ grep -n "esc to interrupt" scripts/detect.sh

› 1. Yes, proceed (y)
  2. Yes, and don't ask again for commands starting with `grep` (p)
  3. No, and tell Codex what to do differently (esc)

Press enter to confirm or esc to cancel
SCREEN
check "$t/approval-quotes-esc-interrupt" approval
cat > "$t/approval-over-working-line" <<'SCREEN'
› Run the integration tests
• Working (12s • esc to interrupt)

Would you like to run the following command?

  $ pytest tests/integration

› 1. Yes, proceed (y)
  2. Yes, and don't ask again for commands starting with `pytest` (p)
  3. No, and tell Codex what to do differently (esc)

Press enter to confirm or esc to cancel
SCREEN
check "$t/approval-over-working-line" approval
cat > "$t/busy-elapsed-hours" <<'SCREEN'
› Run the full overnight fuzz target
• Ran ./scripts/fuzz.sh --all
• Working (2h 03m 10s • esc to interrupt)
────────────────────────────────────────────────────────────────
› Ask Codex to do anything
────────────────────────────────────────────────────────────────
GPT-6-Luna high · ~/proj/fuzz
← for agents · ? for shortcuts
SCREEN
check "$t/busy-elapsed-hours" busy
cat > "$t/busy-unknown-time-form" <<'SCREEN'
› Keep training until loss drops below 0.05
• Ran python3 train.py --resume
• Working (1d 04h 12m • esc to interrupt)
  epoch 412  loss=0.061
────────────────────────────────────────────────────────────────
› Ask Codex to do anything
────────────────────────────────────────────────────────────────
GPT-6-Luna high · ~/proj/train
← for agents · ? for shortcuts
SCREEN
check "$t/busy-unknown-time-form" busy
cat > "$t/busy-other-lead-word" <<'SCREEN'
› Summarize the last 40 turns before continuing
• Compacting (19s • esc to interrupt)
────────────────────────────────────────────────────────────────
› Ask Codex to do anything
────────────────────────────────────────────────────────────────
GPT-6-Luna low · ~/demo
← for agents · ? for shortcuts
SCREEN
check "$t/busy-other-lead-word" busy
cat > "$t/busy-draft-while-running" <<'SCREEN'
› Run the benchmark suite
• Ran cargo bench --no-fail-fast
• Working (34s • esc to interrupt)
────────────────────────────────────────────────────────────────
› After it finishes, compare the timings against main
────────────────────────────────────────────────────────────────
GPT-6-Luna high · ~/proj/bench
← for agents · ? for shortcuts
SCREEN
check "$t/busy-draft-while-running" busy
cat > "$t/busy-footer-only" <<'SCREEN'
› Summarize the diff in src/main.rs
• Ran git diff --stat src/main.rs
  src/main.rs | 14 +++++++-------
• Waiting for model response
────────────────────────────────────────────────────────────────
› Ask Codex to do anything
────────────────────────────────────────────────────────────────
GPT-6-Luna low · ~/demo
esc to interrupt · ? for shortcuts
SCREEN
check "$t/busy-footer-only" busy
cat > "$t/busy-truncated-working-line" <<'SCREEN'
› Check the full test suite on this branch
• Ran pytest -q
  142 passed, 12 running
• Working (1m 08s • esc…
────────────────────────────────────────────────────────────────
› Ask Codex to do anything
────────────────────────────────────────────────────────────────
GPT-6-Luna low · ~/demo
← for agents · ? for shortcuts
SCREEN
check "$t/busy-truncated-working-line" busy
cat > "$t/busy-six-lines-up-with-blanks-and-rules" <<'SCREEN'
› Run the parser test suite
• Running (47s • esc to interrupt)
  Starting 4 test files

  test_footer.sh ok
  test_menu.sh ok
  test_parse.sh ok
  3 passed, 1 running

────────────────────────────────────────────────────────────────
› Ask Codex to do anything
────────────────────────────────────────────────────────────────
GPT-6-Luna low · ~/demo
← for agents · ? for shortcuts
SCREEN
check "$t/busy-six-lines-up-with-blanks-and-rules" busy
cat > "$t/busy-no-rule-lines" <<'SCREEN'
› Run the database migration check
• Ran ls migrations/
• Exploring (1m 05s • esc to interrupt)
› Ask Codex to do anything
GPT-6-Luna low · ~/demo
← for agents · ? for shortcuts
SCREEN
check "$t/busy-no-rule-lines" busy
cat > "$t/busy-older-prompt-and-working" <<'SCREEN'
› Run the database migration
• Ran ./scripts/migrate.sh --check
• Thinking (15s • esc to interrupt)
  Applying 004_add_indexes.sql
────────────────────────────────────────────────────────────────
› Ask Codex to do anything
────────────────────────────────────────────────────────────────
GPT-6-Luna medium · ~/proj/api
← for agents · ? for shortcuts
SCREEN
check "$t/busy-older-prompt-and-working" busy
cat > "$t/typed-two-line-draft" <<'SCREEN'
› Check git status
• Ran git status --short
  M scripts/screen_state.sh
────────────────────────────────────────────────────────────────
› Add a guard for narrow terminals
  when the working line wraps
────────────────────────────────────────────────────────────────
GPT-6-Luna low · ~/demo
← for agents · ? for shortcuts
SCREEN
check "$t/typed-two-line-draft" typed
cat > "$t/typed-four-line-draft" <<'SCREEN'
› What should the release checklist cover?
• I can check whichever items you list.
────────────────────────────────────────────────────────────────
› Before tagging v0.4, verify:
  1. empty composer returns ready
  2. working line returns busy
  3. approval menu returns approval
────────────────────────────────────────────────────────────────
GPT-6-Luna low · ~/demo
← for agents · ? for shortcuts
SCREEN
check "$t/typed-four-line-draft" typed
cat > "$t/typed-draft-quoting-working-line" <<'SCREEN'
› Why did the spinner get stuck yesterday?
• It usually clears once the subprocess exits.
────────────────────────────────────────────────────────────────
› Can you check why this stayed visible:
• Working (7s • esc to interrupt)
────────────────────────────────────────────────────────────────
GPT-6-Luna low · ~/demo
← for agents · ? for shortcuts
SCREEN
check "$t/typed-draft-quoting-working-line" typed
cat > "$t/typed-placeholder-prefix-draft" <<'SCREEN'
› What does the empty input box show?
• When empty, the input shows the default placeholder text.
────────────────────────────────────────────────────────────────
› Ask Codex to do anything about the flaky network test
────────────────────────────────────────────────────────────────
GPT-6-Luna low · ~/demo
← for agents · ? for shortcuts
SCREEN
check "$t/typed-placeholder-prefix-draft" typed
cat > "$t/typed-no-rule-lines-multiline" <<'SCREEN'
› Show the failing test output
• Ran pytest tests/test_parser.py
  FAILED tests/test_parser.py::test_composer_bounds
• The failure happens when the box has no border lines.
› Fix the composer end detection
  so it stops at the status line
GPT-6-Luna low · ~/demo
← for agents · ? for shortcuts
SCREEN
check "$t/typed-no-rule-lines-multiline" typed
cat > "$t/typed-older-empty-placeholder-in-history" <<'SCREEN'
› Ask Codex to do anything
• That line is the empty placeholder shown when no draft is present.
────────────────────────────────────────────────────────────────
› Fix the parser to inspect only the final prompt line
────────────────────────────────────────────────────────────────
GPT-6-Luna low · ~/demo
← for agents · ? for shortcuts
SCREEN
check "$t/typed-older-empty-placeholder-in-history" typed
cat > "$t/ready-quoted-directly-above" <<'SCREEN'
› How do I stop a slow tool call?
• Ran codex --help
• Press "esc to interrupt" to cancel the active run.
────────────────────────────────────────────────────────────────
› Ask Codex to do anything
────────────────────────────────────────────────────────────────
GPT-6-Luna low · ~/demo
← for agents · ? for shortcuts
SCREEN
check "$t/ready-quoted-directly-above" ready
cat > "$t/ready-quoted-six-lines-up" <<'SCREEN'
› Summarize the keyboard shortcuts in Codex
• Note that "esc to interrupt" stops only the active turn.
  Other shortcuts available in the terminal:
  Ctrl+C clears the composer input.
  Up arrow recalls previous prompts.
  Left arrow switches between agents.
  Question mark opens the shortcut list.
────────────────────────────────────────────────────────────────
› Ask Codex to do anything
────────────────────────────────────────────────────────────────
GPT-6-Luna low · ~/demo
← for agents · ? for shortcuts
SCREEN
check "$t/ready-quoted-six-lines-up" ready
cat > "$t/ready-working-line-seven-lines-up" <<'SCREEN'
› Why did the old capture say busy?
• Working (7s • esc to interrupt)
  That line came from a pasted log earlier in the chat.
  The run itself finished two minutes ago.
  All background tasks exited with status 0.
  No files were left modified in the workspace.
  The cache directory is clean.
  You can start a new request whenever ready.
────────────────────────────────────────────────────────────────
› Ask Codex to do anything
────────────────────────────────────────────────────────────────
GPT-6-Luna low · ~/demo
← for agents · ? for shortcuts
SCREEN
check "$t/ready-working-line-seven-lines-up" ready
cat > "$t/ready-older-prompt-in-conversation" <<'SCREEN'
› List the modified files in this branch
• Ran git diff --name-only main
  src/state.sh
  tests/state_test.sh
• Both files are clean and pass shellcheck.
────────────────────────────────────────────────────────────────
› Ask Codex to do anything
────────────────────────────────────────────────────────────────
GPT-6-Luna low · ~/demo
← for agents · ? for shortcuts
SCREEN
check "$t/ready-older-prompt-in-conversation" ready
cat > "$t/ready-truncated-bullet-not-adjacent" <<'SCREEN'
› Show the longest log entry
• Read /var/log/codex/session-2026-12-10-build-output…
• Done; see the archive file for the rest of the entry.
────────────────────────────────────────────────────────────────
› Ask Codex to do anything
────────────────────────────────────────────────────────────────
GPT-6-Luna low · ~/demo
← for agents · ? for shortcuts
SCREEN
check "$t/ready-truncated-bullet-not-adjacent" ready
cat > "$t/ready-quoted-approval-in-transcript" <<'SCREEN'
› What does the confirmation prompt look like?
• It shows a numbered list above the hint:
  1. Yes, proceed (y)
  2. No, cancel (esc)
  Press enter to confirm or esc to cancel
• That hint only appears while waiting for approval.
────────────────────────────────────────────────────────────────
› Ask Codex to do anything
────────────────────────────────────────────────────────────────
GPT-6-Luna low · ~/demo
← for agents · ? for shortcuts
SCREEN
check "$t/ready-quoted-approval-in-transcript" ready
# Unknown bracket shapes fail toward busy only inside the six-line region.
for banner in '• Thinking (about a minute • esc to interrupt)' '• Processing [1:02 • esc to interrupt]' '• A very long activity…'; do
  printf '%s\n' "$banner" '› Ask Codex to do anything' 'GPT-6-Luna low · ~/demo' '← for agents · ? for shortcuts' > "$t/conservative"
  check "$t/conservative" busy
done
# The prompt caller still sees a draft even while the default reader reports busy.
printf '%s\n' '• Working (7s • esc to interrupt)' '› follow up' '  second line' 'GPT-6-Luna low · ~/demo' '← for agents · ? for shortcuts' > "$t/busy-draft"
check "$t/busy-draft" busy
got=$(codex_screen --draft < "$t/busy-draft")
[ "$got" = typed ] && ok 'prompt reader preserves a busy draft' || bad "prompt reader: expected typed, got $got"
# The process probe distinguishes an unavailable snapshot from a definite absence.
ps() { return 1; }
codex_alive; rc=$?
[ "$rc" = 2 ] && ok 'unreadable process check is unknown' || bad "unreadable process check: expected 2, got $rc"
for draft in 'Ask Codex to do anything' 'follow up'; do
  printf '%s\n' "› $draft" 'GPT-6-Luna low · ~/demo · esc to interrupt' > "$t/title-not-footer"
  want=typed; [ "$draft" != 'Ask Codex to do anything' ] || want=ready
  check "$t/title-not-footer" "$want"
done
process_case() (
  . "$root/lib/host-2-codex.sh"
  local mode=$1 calls=0 rc=0
  codex_processes() {
    local n=0; [ ! -f "$t/process-calls" ] || read -r n < "$t/process-calls"
    echo "$((n+1))" > "$t/process-calls"
    case $mode in empty) : ;; unavailable) return 1 ;; gone) [ "$n" != 0 ] && echo 200 || echo 100 ;; *) echo 100 ;; esac
  }
  ps() { case $mode in args) [[ $* != *args=* ]] || return 1; echo node ;; *) return 1 ;; esac; }
  rm -f "$t/process-calls"
  codex_alive || rc=$?
  want=2; [ "$mode" != gone ] || want=1
  [ "$rc" = "$want" ]
)
for process_mode in empty unavailable live args gone; do
  process_case "$process_mode" && ok "process probe: $process_mode" || bad "process probe: $process_mode"
done
# A parenthetical explanation of the key hint is not an elapsed-time banner.
for quote in '• The text (esc to interrupt) appears while a turn runs.' 'The shortcut is [esc to interrupt].'; do
  printf '%s\n' "$quote" '› Ask Codex to do anything' 'GPT-6-Luna low · ~/demo' '← for agents · ? for shortcuts' > "$t/quoted-parenthetical-hint"
  check "$t/quoted-parenthetical-hint" ready
done
# A finished reply must not join a digit and the hint across separate bracket pairs.
for quote in \
  '  - Fixed the footer match (line 214): `esc to interrupt` now needs the last line (see the test).' \
  '  - The reader (codex_screen, line 209) matched "esc to interrupt" anywhere (a bug).' \
  '• All 75 tests pass (3 new), and quoting "esc to interrupt" no longer reads busy (Done when 4).'; do
  printf '%s\n' "$quote" '› Ask Codex to do anything' 'GPT-6-Luna low · ~/demo' '← for agents · ? for shortcuts' > "$t/quoted-separate-brackets"
  check "$t/quoted-separate-brackets" ready
done
for banner in '(00:07 - esc to interrupt)' '(7 seconds, esc to interrupt)'; do
  printf '%s\n' "$banner" '› Ask Codex to do anything' 'GPT-6-Luna low · ~/demo' '← for agents · ? for shortcuts' > "$t/unknown-time-same-brackets"
  check "$t/unknown-time-same-brackets" busy
done
# Guard: the live capture selector reads elapsed fields from the same real screen contract.
eval "$(sed -n '/^past_minute() {/,/^}/p' "$root/tests/live/codex-state.sh")"
past_minute "$root/tests/fixtures-codex/0.174.0/busy-minute-200.screen" && ok 'real 1m 02s capture is past one minute' || bad 'real elapsed fields were not read'
past_minute "$root/tests/fixtures-codex/0.174.0/busy-200.screen" && bad '7s capture accepted as past one minute' || ok 'short real capture is not past one minute'
past_minute "$t/busy-elapsed-hours" && ok 'hour minute and second fields are read' || bad 'hour elapsed fields were not read'
# Queued messages (0.179.0 captures): a queue block right above the box, whole or cut, is a running turn.
new=$root/tests/fixtures-codex/0.179.0
for name in queued-200 queued-52 multi-queued-200 long-queued-200 two-queued-200 two-queued-52 same-first-line-200 same-first-line-52 \
  first-turn-queued-52 draft-queued-200 draft-queued-52 hint-200; do check "$new/$name.screen" busy; done
check "$new/menu-200.screen" typed
block() { printf '%s\n' "$@" '' '────────────────────' '› Ask Codex to do anything' '────────────────────' '  GPT-6-Luna low · ~/demo'; }
block '• old answer' '    shift+← edit last queued message' > "$t/queue-cut"
check "$t/queue-cut" busy
block '• The block ends with:' '  shift+← edit last queued message' > "$t/queue-quoted"
check "$t/queue-quoted" ready
block '    shift+← edit last queued message' '• a later answer' > "$t/queue-old"
check "$t/queue-old" ready
block '    shift+← edit last queued message' '────────────────────' > "$t/queue-above-a-rule"
check "$t/queue-above-a-rule" ready
printf '%s\n' '────────────────────' '›     shift+← edit last queued message' '────────────────────' '  GPT-6-Luna low · ~/demo' > "$t/queue-in-draft"
check "$t/queue-in-draft" typed
# The hint names a key that differs by system (⇧← on macOS, shift+← elsewhere) and that a user can rebind.
mac=$root/tests/fixtures-codex/0.177.4/four-queued-200.screen
check "$mac" busy
want=$(printf '%s\n' '0 1 1 0 1 4' "$(printf '─%.0s' {1..200})" 'early fancy giant happy ideal jolly knock lemon maple noble ocean piano quiet river sunny table under vivid water young zebra alpha bravo carol delta')
for sh in bash /bin/bash; do
  for loc in C en_US.UTF-8; do
    # shellcheck disable=SC2016  # $1 and $2 are the child shell's
    got=$(LC_ALL=$loc "$sh" -c '. "$1"; codex_screen < "$2"; codex_screen --queue < "$2"' _ "$root/lib/host-2-codex.sh" "$mac")
    if [ "$got" = "busy"$'\n'"$want" ]; then ok "Mac capture under $sh, $loc: busy, one block of four"
    else bad "Mac capture under $sh, $loc: $got"; fi
  done
done
for f in "$new/"*.screen; do
  orig=$(cat "$f")
  [[ $orig == *'shift+← edit last queued message'* ]] || continue
  for key in '⇧←' 'ctrl+e' 'fn ←'; do
    keyed=${orig//shift+←/$key}
    for mode in '' --queue; do
      got=$(codex_screen $mode <<<"$keyed"); want=$(codex_screen $mode <<<"$orig")
      if [ "$got" = "$want" ]; then ok "${f##*/} with $key ${mode:-state}: as with shift+←"
      else bad "${f##*/} with $key ${mode:-state}: $got, not $want"; fi
    done
  done
done
for key in '⇧←' 'ctrl+e'; do
  block '• old answer' "    $key edit last queued message" > "$t/queue-cut"
  check "$t/queue-cut" busy
  block '• The block ends with:' "  $key edit last queued message" > "$t/queue-quoted"
  check "$t/queue-quoted" ready
  block "    $key edit last queued message" '• a later answer' > "$t/queue-old"
  check "$t/queue-old" ready
  block "    $key edit last queued message" '────────────────────' > "$t/queue-above-a-rule"
  check "$t/queue-above-a-rule" ready
  printf '%s\n' '────────────────────' "›     $key edit last queued message" '────────────────────' '  GPT-6-Luna low · ~/demo' > "$t/queue-in-draft"
  check "$t/queue-in-draft" typed
done
# The pattern's edges: three words, three or five spaces, and text after the phrase are not the hint.
for row in '    press that to edit last queued message' '   ⇧← edit last queued message' '     ⇧← edit last queued message' \
  '    ⇧← edit last queued message, then send'; do
  block '• The block ends with:' "$row" > "$t/queue-edge"
  check "$t/queue-edge" ready
done
# On purpose: two plain words read busy too, as a list marker does below.
block '• old answer' '    please edit last queued message' > "$t/queue-words"
check "$t/queue-words" busy
# On purpose: a list marker in the key's place reads busy too, the safe way round.
for key in '-' '▸' '•' '2.'; do
  block '• old answer' "    $key edit last queued message" > "$t/queue-marker"
  check "$t/queue-marker" busy
done
rs_summary
