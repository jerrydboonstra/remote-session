#!/usr/bin/env bash
# Pure function seams check lock ownership, the shared ready recheck and unavailable reads; no terminal starts.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
root=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir
scenario() (
  . "$root/lib/host-2-screen.sh"
  . "$root/lib/host-2-codex.sh"
  mode=$1
  message=hello
  case $mode in
    busy-queue|busy-queue-mac|ready-then-busy) message='say tab-one' ;;
    turn-*) message=hello ;;
    draft-approval|draft-approval-busy) message=$'1. Check the build\n2. Then reply\nPress enter to confirm or esc to cancel' ;;
    draft-approval-prefix) message=$'prefix 1. Check the build\n2. Then reply\nPress enter to confirm or esc to cancel' ;;
  esac
  STATE=$t/$mode; mkdir -p "$STATE"
  cmd=send NAME_RE='^[a-z][a-z0-9-]*$' TLOCK='' S=rs-demo PT=''
  codex_lookup() { printf '%s\n' socket '' rs-demo '100/$1/200'; }
  fail() { echo "remote-session: $*" >&2; exit 5; }
  say() { printf '%s\n' "$*"; }
  busy_typing() { echo 'typing lock unavailable' >&2; exit 1; }
  type_lock() {
    echo lock >> "$STATE/actions"
    [ "$mode" != lock-failed ] || return 1
    TLOCK=held
    trap type_unlock EXIT
  }
  type_unlock() { echo unlock >> "$STATE/actions"; TLOCK=''; trap - EXIT; }
  locked() { [ -n "$TLOCK" ] || echo "UNLOCKED:$1" >> "$STATE/actions"; }
  codex_alive() { locked process; [ "$mode" != process-unavailable ] || return 2; }
  pane() {
    locked pane
    local reads=0 stage=''
    [ ! -f "$STATE/reads" ] || read -r reads < "$STATE/reads"
    echo "$((reads+1))" > "$STATE/reads"
    [ "$mode" != screen-unavailable ] || return 1
    [ ! -f "$STATE/stage" ] || read -r stage < "$STATE/stage"
    if [[ $mode = turn-* ]]; then
      # A send that began busy. turn-over: the turn stays ended. turn-flickers: every second reading shows it running.
      if [ -z "$stage" ]; then cat "$root/tests/fixtures-codex/0.174.0/busy-200.screen"
      elif [ "$stage" = entered ]; then
        printf '%s\n' '• earlier answer' '› hello' '• answer' '────────────────────' '› Ask Codex to do anything' '────────────────────' 'GPT-6-Luna low · ~/demo'
      else
        [ "$mode" = turn-flickers ] && [ $((reads % 2)) = 0 ] && printf '%s\n' '• Working (3s • esc to interrupt)'
        printf '%s\n' '• earlier answer' '' '────────────────────' '› hello' '────────────────────' 'GPT-6-Luna low · ~/demo'
      fi
    elif { [[ $mode = busy-queue* ]] && [ -z "$stage" ]; } || { [ "$mode" = ready-then-busy ] && [ -z "$stage" ] && [ "$reads" -gt 0 ]; }; then
      cat "$root/tests/fixtures-codex/0.174.0/busy-200.screen"
    elif [[ $mode = busy-queue* || $mode = ready-then-busy ]] && [ "$stage" = pasted ]; then
      cat "$root/tests/fixtures-codex/0.179.0/hint-200.screen"
    elif [[ $mode = busy-queue* || $mode = ready-then-busy ]] && [ "$stage" = entered ]; then
      local queued_screen
      queued_screen=$(cat "$root/tests/fixtures-codex/0.179.0/queued-200.screen")
      [ "$mode" != busy-queue-mac ] || queued_screen=${queued_screen//shift+←/⇧←}
      printf '%s\n' "$queued_screen"
    elif [ "$stage" = pasted ]; then
      if [ "$mode" = draft-approval-prefix ]; then
        printf '%s\n' '• earlier answer' '' '› prefix 1. Check the build' '  2. Then reply' '  Press enter to confirm or esc to cancel' 'GPT-6-Luna low · ~/demo'
        return
      fi
      if [[ $mode = draft-approval || $mode = draft-approval-busy ]]; then
        printf '%s\n' '• earlier answer' '' '› 1. Check the build' '  2. Then reply' '  Press enter to confirm or esc to cancel' 'GPT-6-Luna low · ~/demo'
      elif [ "$mode" = busy-short ]; then printf '%s\n' '› [Pasted Content 5 chars]' 'GPT-6-Luna low · ~/demo'
      else printf '%s\n' '› hello' 'GPT-6-Luna low · ~/demo'; fi
    elif [ "$stage" = entered ]; then
      if [[ $mode = moving-busy || $mode = busy-short || $mode = busy-mixed ]]; then
        printf '%s\n' '────────────────────────────────────────────────────'
        case $mode in
          moving-busy) printf '%s\n' '› ello' ;;
          busy-short) printf '%s\n' '› [Pasted Content 6 chars]' ;;
          busy-mixed) printf '%s\n' '› ello' '  private words' ;;
        esac
        printf '%s\n' '────────────────────────────────────────────────────' 'GPT-6-Luna low · ~/demo' 'tab to queue message'
      elif [[ $mode = busy-empty || $mode = draft-approval-busy ]]; then
        cat "$root/tests/fixtures-codex/0.174.0/busy-footer-before-short-200.screen"
      elif [[ $mode = draft-approval || $mode = draft-approval-prefix ]]; then
        printf '%s\n' '• earlier answer' '' '› 1. Check the build' '  2. Then reply' '  Press enter to confirm or esc to cancel'
      elif [ "$mode" = real-approval ]; then
        cat "$root/tests/fixtures-codex/0.174.0/approval-52.screen"
      elif [ "$mode" = moving-idle ]; then
        printf '%s\n' '› ello' 'GPT-6-Luna low · ~/demo'
      else printf '%s\n' '› hello' '• answer' '────────────────────────────────────────────────────' '› Ask Codex to do anything' '────────────────────────────────────────────────────' 'GPT-6-Luna low · ~/demo'; fi
    else cat "$root/tests/fixtures-codex/0.174.0/ready-200.screen"; fi
  }
  put() { locked paste; echo paste >> "$STATE/actions"; echo pasted > "$STATE/stage"; }
  tm() {
    locked terminal
    case ${1:-} in
      display-message|display) printf '200x50\n' ;;
      send-keys)
        echo "${@: -1}" >> "$STATE/actions"
        if [ "$mode" != lost ] || [ "$(grep -cx Enter "$STATE/actions")" -gt 1 ]; then echo entered > "$STATE/stage"; fi ;;
      *) echo "unexpected terminal operation: $*" >&2; return 1 ;;
    esac
  }
  sleep() { echo "sleep:$1" >> "$STATE/actions"; }
  codex_millis() {
    local now=0
    [ ! -f "$STATE/clock" ] || read -r now < "$STATE/clock"
    echo "$((now+500))" > "$STATE/clock"
    echo "$now"
  }
  codex_gate demo "$message"
)
for mode in busy-queue busy-queue-mac turn-over turn-flickers success lost moving-idle draft-approval draft-approval-prefix real-approval draft-approval-busy moving-busy busy-short busy-mixed busy-empty lock-failed ready-then-busy process-unavailable screen-unavailable; do
  rc=0; out=$(scenario "$mode" 2>&1) || rc=$?
  want=5
  case $mode in turn-over|success|lost|busy-empty|real-approval|draft-approval-busy|busy-queue|busy-queue-mac|ready-then-busy) want=0 ;; lock-failed) want=1 ;; esac
  [ "$rc" = "$want" ] && ok "$mode: exit $want" || bad "$mode: wanted $want, got $rc/$out"
  actions=$t/$mode/actions
  locks=$(grep -cx lock "$actions" 2>/dev/null || true)
  [ "$locks" = 1 ] && ok "$mode: caller takes the lock once" || bad "$mode: lock calls=$locks"
  if [[ $mode = turn-over || $mode = turn-flickers ]]; then
    enters=1; [ "$mode" != turn-flickers ] || enters=0
    if [ "$(grep -cx Enter "$actions")" = "$enters" ] && ! grep -qx Tab "$actions"; then ok "$mode: $enters Enter(s), no Tab"
    else bad "$mode: keys: $(tr '\n' ' ' < "$actions")"; fi
  elif [[ $mode = success || $mode = lost || $mode = moving-idle || $mode = draft-approval || $mode = draft-approval-prefix || $mode = real-approval || $mode = draft-approval-busy || $mode = moving-busy || $mode = busy-short || $mode = busy-mixed || $mode = busy-empty ]]; then
    enters=1; [ "$mode" != lost ] || enters=2
    [ "$(grep -cx paste "$actions" 2>/dev/null)" = 1 ] && [ "$(grep -cx Enter "$actions" 2>/dev/null)" = "$enters" ] && ok "$mode: one paste and $enters Enter(s)" || bad "$mode: paste/Enter count"
    ! grep -q '^UNLOCKED:' "$actions" && [ "$(tail -1 "$actions")" = unlock ] && [ "$(grep -cx unlock "$actions")" = 1 ] && ok "$mode: lock held through the last operation" || bad "$mode: lock released during delivery"
    [ "$mode" != moving-busy ] || { grep -qF 'not confirmed: the text is still in the box' <<<"$out" && ok 'moving busy draft remains unconfirmed' || bad "moving busy draft: $out"; }
    [ "$mode" != moving-idle ] || { grep -qF 'not confirmed: the text is still in the box' <<<"$out" && ok 'moving idle draft remains unconfirmed' || bad "moving idle draft: $out"; }
  elif [[ $mode = busy-queue* || $mode = ready-then-busy ]]; then
    if [ "$(grep -cx paste "$actions" 2>/dev/null)" = 1 ] && [ "$(grep -cx Tab "$actions" 2>/dev/null)" = 1 ] && ! grep -qx Enter "$actions"; then ok "$mode: one paste, one Tab, no Enter"
    else bad "$mode: paste/key count"; fi
    if [ "$out" = 'queued (it was busy)' ]; then ok "$mode: a send to a busy Codex session is queued"; else bad "$mode: $out"; fi
  else
    if ! grep -qE '^(paste|Enter|Tab)$' "$actions" 2>/dev/null; then ok "$mode: nothing typed"; else bad "$mode typed"; fi
  fi
done
# Call the host directly: CLI send's plain_text check must not mask this guard.
. "$root/tests/lib/bang-prefixes.sh"
sendcheck() (
  export LC_ALL=$1
  . "$root/lib/host-2-screen.sh"
  . "$root/lib/host-2-codex.sh"
  type_lock() { echo 'reached typing lock'; exit 42; }
  codex_send demo "$2"
)
for loc in "${bang_locales[@]}"; do
  for lead in "${bang_prefixes[@]}"; do
    rc=0; out=$(sendcheck "$loc" "$lead!id" 2>&1) || rc=$?
    [ "$rc" = 64 ] && [ "$out" = 'remote-session: Codex send requires plain text, without a leading / or ! or control characters other than newline and tab' ] \
      && ok "host Codex refuses $(printf %q "$lead")! under $loc before locking" || bad "host Codex prefix: exit $rc: $out"
  done
  for message in 'hello!' $'\xef\xbb\xbfhello!' ' hello!' $'line one\n\tline two!'; do
    rc=0; out=$(sendcheck "$loc" "$message" 2>&1) || rc=$?
    [ "$rc" = 42 ] && [ "$out" = 'reached typing lock' ] \
      && ok "host Codex accepts $(printf %q "$message") under $loc" || bad "host Codex control: exit $rc: $out"
  done
  for message in '' '   ' '/help' $'a\rb'; do
    rc=0; out=$(sendcheck "$loc" "$message" 2>&1) || rc=$?
    [ "$rc" = 64 ] && ok "host Codex keeps existing refusal $(printf %q "$message") under $loc" || bad "host Codex old refusal: exit $rc: $out"
  done
done

rs_summary
