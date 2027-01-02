# deny_prompt: Escape at a permission prompt. The dialog closing is the answer. What the turn does next is the model's
# (in 2.1.296 it may go on), so this doesn't wait for it: Denied reads busy until a Stop, or a screen that shows the
# turn over
deny_prompt() {
  local i; tm send-keys -t "=$S:" Escape
  for i in $(seq 1 40); do sleep 0.25; at_prompt || { echo "$(date +%s) Denied" >> "$EV"; say "denied; the session may keep working, so wait for idle before you send"; exit 0; }; done
  fail "pressed Escape, but the dialog is still up after 10s; check with screen"
}
# dlg_read: the open permission dialog, for approve. The dialog is the lines after a border, down to the highlighted "❯ 1. Yes" under it (else the first "1. Yes"), from the last border that has one. The
# text is taken at that line, so a border drawn under the dialog (as one is under AskUserQuestion's) does not drop it, and a
# "1. Yes" the command itself draws does not cut it short. The block, down to the next border or the pane's end, must hold
# one "❯" option line, on "1. Yes". A "❯ 1. Yes" higher up (quoted, or an earlier dialog's) is not this one's.
# A later block with a "❯" option and no "1. Yes" (a question) takes the answer back.
# dlg_read's first line is that answer and whether the dialog's top border is on the screen (1 or 0 each), the rest is
# the dialog's text
dlg_read() {
  pane | awk 'function shut() { if (taken) { out = text; top = bord; ok = (marks == 1 && yes == 1) } else if (marks) ok = 0; n = 0; delete d; taken = 0; hl = 0; marks = 0; yes = 0 }
  function keep(   i) { taken = 1; text = ""; for (i = 1; i <= n; i++) if (d[i] !~ /^[[:space:]]*$/) text = text d[i] "\n" }
  /^────────/ { shut(); bord = 1; next }
  /^ *❯ *[0-9]+\./ { marks++ }
  /^ *❯ *1\. Yes/ { yes++ }
  !hl && /^ *❯ *1\. Yes/ { hl = 1; keep() }
  !taken && /^ *1\. Yes/ { keep() }
  { d[++n] = $0 }
  END { shut(); print ok + 0, top + 0; printf "%s", out }'
}
# what a dialog asks to do, from its text. A command (and any dialog not named here) draws it between two ╌ lines, after a
# "│" on 2.1.346: a line wrapped at a word goes on with a space, one cut mid-word filled its line. A file or fetch dialog
# asks about what stands between its title and its ╌ lines (they hold the content); a dialog with no ╌ lines about the line
# under its title
dlg_asks() {
  LC_ALL=C awk 'function chars(s) { gsub(/[\200-\277]/, "", s); return length(s) }
  { l[NR] = $0 }
  /^ *(╌)+ *$/ { if (!a) a = NR; b = NR }
  END {
    if (l[1] ~ /^ *((Create|Edit|Overwrite|Write|Read) (file|notebook)|Fetch)( |$)/) { from = 2; to = a ? a : 3 }
    else if (a) { from = a + 1; to = b }
    else { if (l[1] !~ /^ *Bash command( |$)/) print l[2]; exit }
    for (i = from; i < to; i++) { s = l[i]; sub(/^ *(│)? ?/, "", s)
      out = out (i == from ? "" : full && s !~ /^ / ? "" : " ") s; full = (a && chars(l[i]) >= chars(l[a]) - 1) }
    print out }' <<<"$1"
}
squeeze() { printf %s "$1" | LC_ALL=C tr -s '[:space:]' ' ' | sed 's/^ //; s/ $//'; }
# modeline: the permission mode as the status line shows it ("⏸ manual mode on", "⏵⏵ auto mode on"), or nothing when the pane
# shows no status line. The status line is not the last line of the pane: a session that has started a turn, or shows an
# incoming message, has transcript text around it. So it is the first line under the prompt line (the last one that starts
# with ❯) that has the shape of a status line, a ⏸ or ⏵⏵ glyph and then a mode; text that merely mentions a mode never counts.
modeline() {
  pane | LC_ALL=C awk '
    { l[NR] = $0; if ($0 ~ /^❯/) p = NR }
    END { re = "^[ \t]*(-- [A-Z]+ -- )?(⏸|⏵⏵|⏵)[ \t]*((manual|auto|plan) mode on|accept edits on|bypass permissions on)"
          if (p) for (i = p + 1; i <= NR; i++) if (l[i] ~ re) { print l[i]; exit } }' \
    | sed -E 's/^ *(-- [A-Z]+ -- )?//; s/ \(shift\+tab[^)]*\)//; s/ · .*//'
}
# turn_started: the session has begun a turn and is not to be stopped: the events file holds a prompt or tool event, or the
# screen shows the interrupt hint Claude draws while a turn runs
turn_started() { grep -qE ' (UserPromptSubmit|PreToolUse|PostToolUse)$' "$EV" 2>/dev/null || pane | grep -q 'esc to interrupt'; }
code() { case $1 in idle) echo 0 ;; busy) echo 1 ;; permission) echo 2 ;; exited) echo 3 ;; typed) echo 6 ;; limit) echo 7 ;; dialog) echo 9 ;; question) echo 9 ;; *) echo 4 ;; esac; }
# The typing lock. Two remote-sessions typing into one session at once leave one command twice, unsent, in its prompt box, so
# every put runs under a lock: a folder under $STATE/typing, one per tmux server and session, held from the empty-box check
# through the paste and its Enter, never through the wait for what comes of it. A lock older than 120s was left by a dead run.
# debt: a holder stalled for over 120s loses its lock while still alive, and one that lets go just as it is broken can cost the
# next holder its lock; upgrade: refresh the folder's time while holding it
TLOCK="" TTOKEN=""
type_age() { local m now; m=$(stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null) || return 1; now=$(date +%s); echo $(( now - m )); }
type_key() { local k; k=$(tm display-message -p -t "${PT:-=$S:}" '#{socket_path}' 2>/dev/null)/$S; k=${k//[^A-Za-z0-9._-]/_}
  [ ${#k} -le 200 ] || k=${k: -200}; printf %s "$k"; }
# type_break <lock>: remove a stale lock. Only the one that makes <lock>+break may, and it looks at the age again, so a second
# waiter can't remove the lock the first has just taken
type_break() {
  local m=$1+break a
  if ! mkdir "$m" 2>/dev/null; then a=$(type_age "$m") && [ "$a" -gt 120 ] && rmdir "$m" 2>/dev/null; return 0; fi
  a=$(type_age "$1") && [ "$a" -gt 120 ] && rm -rf "$1"
  rmdir "$m" 2>/dev/null; return 0
}
# type_lock <kind> [skip]: take this session's typing lock, waiting up to 30s; 1 when another still holds it, and, with skip,
# at once when the holder is of the same kind (a second reload would only reload again). Held already: nothing to do
type_lock() {
  [ -z "$TLOCK" ] || return 0
  local kind=$1 skip=${2:-} lock end held age probe reason checked=""
  mkdir -p "$STATE/typing" || fail "couldn't make $STATE/typing"
  lock=$STATE/typing/$(type_key); TTOKEN="$kind $$ $RANDOM$RANDOM"; end=$((SECONDS + 30))
  until mkdir "$lock" 2>/dev/null; do
    if [ -z "$checked" ]; then
      # A separate folder distinguishes an unwritable parent from a session lock changing hands.
      probe=$STATE/typing/.probe-$$-${TTOKEN##* }
      reason=$(python3 -I - "$probe" <<'PY'
import os, sys
try:
    os.mkdir(sys.argv[1])
    os.rmdir(sys.argv[1])
except OSError as error:
    print(error.strerror)
    sys.exit(1)
PY
      ) || fail "can't write to $STATE/typing: $reason; run this outside the sandbox, or let it write there"
      checked=1
    fi
    age=$(type_age "$lock") && [ "$age" -gt 120 ] && type_break "$lock"
    if [ -n "$skip" ]; then held=""; read -r held _ 2>/dev/null < "$lock/owner"; [ "$held" != "$kind" ] || [ ! -d "$lock" ] || return 1; fi
    [ "$SECONDS" -lt "$end" ] || return 1
    sleep 0.2
  done
  TLOCK=$lock; printf '%s\n' "$TTOKEN" > "$lock/owner"
  trap type_unlock EXIT   # fail exits mid-paste
}
# type_unlock: release the lock, unless it was taken from us as stale and is another's now
type_unlock() {
  local o=""; [ -n "$TLOCK" ] || return 0
  read -r o 2>/dev/null < "$TLOCK/owner"; [ "$o" != "$TTOKEN" ] || rm -rf "$TLOCK"
  TLOCK=""; trap - EXIT
}
# busy_typing: the refusal when the lock can't be had; nothing was typed. Exit 1, as reload's skipped
busy_typing() { echo "remote-session: ${S#rs-}: skipped (another remote-session is typing into it)" >&2; start_left; exit 1; }
# own_reloads: the box holds one or more copies of /reload-plugins and nothing else: a reload's leftover, or the same command
# typed by hand, which the reload then runs
own_reloads() { local b; b=$(input_text | tr -d '[:space:]'); [ -n "$b" ] && [ -z "${b//\/reload-plugins/}" ]; }
# clear_reloads: empty a box that own_reloads; a second Ctrl-C only while it still does (on an empty box it counts toward quitting)
clear_reloads() { local i; for i in 1 2; do own_reloads || return 0; tm send-keys -t "${PT:-=$S:}" C-c; sleep 0.5; done; ! own_reloads; }
# exit_claude: /exit into a claude that is to leave. Text left in the box would join it: Ctrl-C clears it (on an empty box it
# only arms a second Ctrl-C). 1, typing nothing, when another remote-session holds the lock
exit_claude() {
  local i
  type_lock exit || return 1
  for i in 1 2; do [ -n "$(input_text)" ] || break; tm send-keys -t "=$S:" C-c; sleep 0.5; done
  put /exit; sleep 0.3; tm send-keys -t "=$S:" Enter
  type_unlock
}
# bang_first <text>: the first visible character is ! after whitespace, controls and the listed Unicode marks.
# Read bytes under C so locale cannot change the check. Keep this list in step with its twin in lib/caller-1-helpers.sh.
# Each mark is compared with the first 3 bytes, not stripped with ${t#"$u"}: bash 3.2 walks the whole text for that, once per mark.
bang_first() ( LC_ALL=C; t=$1
  while :; do
    was=$t; t=${t#"${t%%[![:space:][:cntrl:]]*}"}
    for u in $'\xc2\x85' $'\xc2\xa0' $'\xe1\x9a\x80' $'\xe1\xa0\x8e' $'\xe2\x80'{$'\x80',$'\x81',$'\x82',$'\x83',$'\x84',$'\x85',$'\x86',$'\x87',$'\x88',$'\x89',$'\x8a',$'\x8b',$'\x8c',$'\x8d',$'\x8e',$'\x8f',$'\xa8',$'\xa9',$'\xaf'} \
      $'\xe2\x81\x9f' $'\xe2\x81\xa0' $'\xe3\x80\x80' $'\xef\xbb\xbf'; do case ${t:0:3} in "$u"*) t=${t:${#u}} ;; esac; done
    [ "$t" != "$was" ] || break
  done
  [[ $t == !* ]] )
# paste_safe <text> <what>: the host's own check of text bound for Claude's prompt box (the caller refuses it first, with 64):
# no leading "!" (shell mode: the Enter would run it on the host) and no control character but newline, tab and CR
# tr, not ${1//$'\n'/}: bash 3.2 (a Mac host's) takes minutes over that on a long text with many lines
paste_safe() {
  local c
  c=$(printf %s "$1" | LC_ALL=C tr -d '\n\t\r') || fail "$2 could not be checked. Nothing was typed"
  ! bang_first "$1" || fail "$2 starts with \"!\", which Claude Code runs as a shell command; nothing was typed"
  [[ $c != *[[:cntrl:]]* ]] || fail "$2 holds a control character other than newline, tab and carriage return; nothing was typed"; }
# unpushed <dir>: a commit in <dir> that no remote branch has, from HEAD or from its reflog, which clean's `git worktree remove`
# deletes (a commit a detached HEAD moved off is only there). Prints nothing when there is none; fails when git can't tell.
# git log -g exits 0 with no output for a reflog it can't open, so that is checked first
unpushed() { local rl; rl=$(git -C "$1" rev-parse --absolute-git-dir 2>/dev/null)/logs/HEAD; [ ! -e "$rl" ] || [ -r "$rl" ] || return 1
  rl=$(git -C "$1" log -g --no-show-signature --format=%H HEAD 2>/dev/null) && git -C "$1" rev-list -1 HEAD $rl --not --remotes 2>/dev/null; }

# put <text>: into the pane as a bracketed paste (a multi-line message stays one message), no Enter. The text goes
# to tmux on stdin: tmux caps a client command's size, so set-buffer with a long brief as its argument fails
put() {
  [ -n "$TLOCK" ] || fail "put without the typing lock"
  printf '%s' "$1" | tm load-buffer -b "$S" - || fail "tmux couldn't take the text into a buffer"
  # -d drops the buffer after a paste that worked; a paste that failed leaves it, so it is deleted here, whatever the text was
  tm paste-buffer -p -d -b "$S" -t "${PT:-=$S:}" || { tm delete-buffer -b "$S" >/dev/null 2>&1; fail "tmux couldn't paste the text into $S"; }
}
# box_is <text>: the prompt box holds exactly that text. Compared as the pane wraps it, so without whitespace, and
# without the hint Claude shows while a message is queued.
box_is() { [ "$(input_text | grep -vxF 'Press up to edit queued messages' | tr -d '[:space:]')" = "$(printf %s "$1" | tr -d '[:space:]')" ]; }
# box_pasted: the box holds Claude's "[Pasted text" placeholder, which a long or multi-line paste shows in place of its text
box_pasted() { [[ $(input_text | tr -d '[:space:]') == "[Pastedtext"* ]]; }
# clear --save's two refusals, before any key: Ctrl-C empties the whole box, so a box the copy can't hold is left
# save_top: the box's top edge is on screen above the draft: the line under the upper border starts with the prompt's mark.
# One border, or text between two that isn't a box's first line, means the draft runs above the screen
save_top() {
  GHOST= nodim | LC_ALL=C awk '/^────────/ { b[++n] = NR } { l[NR] = $0 }
    END { exit !n || (n > 1 && l[b[n-1] + 1] ~ /^([ \t]|\302\240)*(>|❯|!)/) ? 0 : 1 }' ||
    { say "left: the draft runs above the top of the screen, so the copy would miss lines"; exit 5; }
}
# save_whole <draft>: no pasted block, which the screen shows only as a "[Pasted text" placeholder
save_whole() {
  [[ $(tr -d '[:space:]' <<<"$1") != *"[Pastedtext"* ]] || { say "left: the draft holds a pasted block the copy can't keep"; exit 5; }
}
# keep600 <file> <text>: write a record that holds a message's text with mode 600, as the .draft and .rc records are; a new
# file moved into place, so an older record's 644 goes too
keep600() { ( umask 077; printf '%s' "$2" > "$1.$$" ) && mv -f "$1.$$" "$1"; }

# suspended_abort <text>: claude was suspended between the paste and an Enter, so the shell is in front: no Enter, and one
# Ctrl-C, which empties the shell's line and can't reach the stopped claude. <name>.pending stays, in case claude had the
# paste already: the next send then clears it
# debt: a Ctrl-Z between the last check and the Enter still reaches the shell; a shell without bracketed paste runs a
# multi-line text's lines at the paste itself; and an fg typed between the check and this Ctrl-C hands it to claude, which
# clears the text when idle and may interrupt a turn when busy. Upgrade: a paste claude itself acknowledges
suspended_abort() {
  local sent="nothing was sent"
  [[ $1 != *$'\n'* ]] || sent="its lines may have reached the shell"
  tm send-keys -t "=$S:" C-c
  fail "${S#rs-} is suspended before the Enter; $sent; run fg there, then send again"
}

# paste_prompt <text> [retry]: put, then Enter on its own; a start passes retry, which sends the Enter once more if it was lost (below). The text is kept in <name>.pending until its prompt event shows the Enter
# landed, or until a queue or slash command (which fire none) is told apart by what came after; a stop removes it. So a later send can tell its own leftover text from an owner's
# draft: only a box that still holds exactly that text is cleared. Test-only: a <name>.drop-enter file makes the next
# paste_prompt skip its Enter once, which is how tests/live.sh strands a message.
# (named so as not to shadow paste(1): a function named paste once made the --allow list empty)
paste_prompt() {
  local was before i dropped="" retried="" retry=${2:-} pend=$STATE/${S#rs-}.pending
  type_lock send || busy_typing
  claude_suspended && fail "$(suspended_why "${S#rs-}")"
  was=$(state); before=$(events)
  keep600 "$pend" "$1"
  put "$1"
  sleep 0.5
  if [ -e "$STATE/${S#rs-}.drop-enter" ]; then rm -f "$STATE/${S#rs-}.drop-enter"; dropped=1
  # before the dialog check below, which would leave the text on the shell's line
  elif claude_suspended; then suspended_abort "$1"
  # a permission prompt or dialog that opened since send's check (a busy turn reaching a tool) would take this Enter as its
  # answer; the record stays, so a send after it is dealt with clears the text
  elif at_prompt || dialog_open; then
    fail "the text was pasted, but a permission prompt or dialog opened before its Enter; no Enter was sent. Read it with screen; once it is dealt with, the next send clears the text"
  else tm send-keys -t "=$S:" Enter || fail "the text was pasted, but tmux couldn't send its Enter; check with screen"; fi
  type_unlock
  # sent while busy, Claude queues it, and its prompt event may fire at once, before Claude takes it. A queued message
  # leaves the box empty (Claude shows its "Press up to edit queued messages" hint there), so text still in the box
  # a second later means the Enter was lost; the record stays for the next send
  if [ "$was" = busy ]; then
    sleep 1; { box_is "$1" || box_pasted; } && fail "sent while busy, but the Enter was lost: the text is still in the prompt box; the next send, once the turn has ended, clears it"
    rm -f "$pend"; QUEUED=1
    # a start's brief (retry) went in only when something shows it: its UserPromptSubmit, or a turn's event after the paste. An
    # empty box alone is not enough. A slash command fires no UserPromptSubmit, so it is taken as sent, as before
    [ -n "$retry" ] && [[ $1 != /* ]] || return 0
    for i in $(seq 1 120); do
      tail -n +"$((before + 1))" "$EV" 2>/dev/null | grep -qE ' (UserPromptSubmit|PreToolUse|PostToolUse|Permission|Approved|Denied|Stop)$' && return 0
      [ "$(state)" = exited ] && fail "claude exited"
      sleep 0.25
    done
    fail "sent while busy, but the prompt wasn't seen to go in within 30s (no prompt or turn event after the paste; claude reads a message typed while busy once the running tools finish, or when its turn ends); check with screen"
  fi
  # a slash command runs locally: no prompt event (/clear fires SessionEnd and SessionStart,
  # /help none at all), so there is nothing to wait for. Text still in the box a second later means the Enter was lost, as on the busy path
  if [ -z "$dropped" ] && [[ $1 == /* ]]; then
    sleep 1; { box_is "$1" || box_pasted; } && fail "sent, but the Enter was lost: the text is still in the prompt box; the next send clears it"
    rm -f "$pend"; COMMAND=1; return 0
  fi
  # otherwise wait for this message's own UserPromptSubmit, so an idle check right after is true
  for i in $(seq 1 120); do
    sleep 0.25
    tail -n +"$((before + 1))" "$EV" 2>/dev/null | grep -q ' UserPromptSubmit$' && { rm -f "$pend"; return 0; }
    # a start's prompt (retry): a loaded host sometimes takes the paste and drops the Enter, so with the text still in the
    # box and no prompt event after 2 seconds, the Enter goes again, once. A send to a session keeps its error instead
    # (the caller sees the lost Enter, and the next send clears the text)
    if [ -n "$retry" ] && [ -z "$retried" ] && [ "$i" -ge 8 ] && { box_is "$1" || box_pasted; }; then
      # under the lock again, and the box looked at again: another caller's paste must not be what this Enter sends
      if type_lock send; then
        if box_is "$1" || box_pasted; then ! claude_suspended || suspended_abort "$1"; tm send-keys -t "=$S:" Enter || fail "the prompt's Enter was lost, and tmux couldn't send it again; check with screen"; fi
        type_unlock
      fi
      retried=1; continue
    fi
    # an event that says a turn is running (a tool, a permission prompt, a turn's end) and no prompt: the session was mid-turn
    # after all, so Claude queued it. A late SessionStart or SessionEnd says nothing of the kind; the wait goes on
    if tail -n +"$((before + 1))" "$EV" 2>/dev/null | grep -qE ' (PreToolUse|PostToolUse|Permission|Approved|Denied|Stop)$'; then
      { box_is "$1" || box_pasted; } && { [ -n "$retry" ] && [ -z "$retried" ] && continue; fail "sent, but the Enter was lost: the text is still in the prompt box; the next send, once the turn has ended, clears it"; }
      rm -f "$pend"; QUEUED=1; return 0
    fi
    [ "$(state)" = exited ] && { rm -f "$pend"; fail "claude exited"; }
  done
  { box_is "$1" || box_pasted; } && fail "sent, but the Enter was lost: the text is still in the prompt box and no prompt event came in 30s; the next send clears it"
  fail "sent, but no prompt event in 30s (only events that show no turn came, so it may be held behind a compaction or a dialog); check with screen before sending it again"
}
# draft_text: the box's text, less Claude's own hint "Press up to edit queued messages", which fills it while a message is queued
draft_text() { input_text | grep -vxF 'Press up to edit queued messages' || true; }
# Remote Control, read from the plain screen (screens captured from Claude Code 2.1.325: tests/fixtures-dialog/rc-*.screen).
# rc_state: on, off or unknown. The banner's folder line ends " · /rc" while Remote Control is on (" · /rc connecting…" as it
# connects) and has no such ending when it is off; /remote-control prints "/remote-control is active · <link>" when it switches
# it on and "⎿  Remote Control disconnected." when it is switched off (2.1.328 draws a no-break space after the "⎿" and one plain space,
# 2.1.325 two plain spaces: every no-break space is read as a space first). The last of those lines on the screen is the latest
# word; a banner that has scrolled away, with none of the others on screen, is unknown. Only lines of that exact shape count,
# so the same words quoted in a reply do not
rc_state() {
  pane | LC_ALL=C awk '
    { gsub(/\302\240/, " ") }
    /^ *▝▝ +▝▝ +[~\/]/ { s = ($0 ~ / · \/rc( connecting…)?[ \t]*$/) ? "on" : "off" }
    /^  \/remote-control is active · / { s = "on" }
    /^  ⎿  Remote Control disconnected\.[ \t]*$/ { s = "off" }
    END { print (s == "" ? "unknown" : s) }'
}
# rc_disconnected_line: the screen has the "⎿  Remote Control disconnected." line (no-break spaces read as spaces, as in rc_state)
rc_disconnected_line() { pane | LC_ALL=C awk '{ gsub(/\302\240/, " ") } /^  ⎿  Remote Control disconnected\./ { f = 1 } END { exit f ? 0 : 1 }'; }
# rc_menu_open: /remote-control's menu is on the screen (Disconnect this session, Show QR code, Continue; it ends "Esc to continue"
# or, as 2.1.327 draws it, "Esc to close"). Like dialog_open it reads where Claude Code draws it: the pane's footer (pane_footer) says "Esc to continue" or "Esc to close"
# and the pane shows "Disconnect this session", so the menu's words quoted in the transcript above the prompt box do not count
rc_menu_open() { local p; p=$(pane); grep -q 'Disconnect this session' <<<"$p" && pane_footer <<<"$p" | grep -qE '[Ee]sc to (continue|close)'; }
# rc_selected: the menu line the pointer is on, without the pointer ("Continue", "Disconnect this session"), or nothing
rc_selected() {
  pane | LC_ALL=C awk '/^ +❯ (Disconnect this session|Show QR code|Continue)/ { sub(/^ +❯ /, ""); sub(/ {2,}.*$/, ""); print; exit }'
}
# rc_record_set <on|off>: the state remote-session last switched this session to, kept in $STATE/<name>.rc (mode 600) beside the other
# per-session records, because a banner that has scrolled away tells nothing. A start with --remote-control writes on, a plain start and
# stop remove it, and a switch that succeeded writes its result. A switch made by hand (typing /remote-control) is not in it
rc_record_set() { [ -n "${RCREC:-}" ] || return 0; ( umask 077; printf '%s\n' "$1" > "$RCREC.$$" ) && mv -f "$RCREC.$$" "$RCREC"; }
# rc_record_get: on or off from the record, or nothing when there is none (or it holds anything else)
rc_record_get() { local w=""; [ -n "${RCREC:-}" ] && [ -f "$RCREC" ] && read -r w < "$RCREC"; case $w in on|off) echo "$w" ;; esac; return 0; }
# rc_resolve: "<on|off|unknown> <source>". An open menu proves on (source menu): /remote-control opens it only while Remote Control is
# on. Otherwise the screen's own word when it has one (source screen, the latest word wins over any record), else the record
# (source record), else unknown
rc_resolve() {
  local w r
  if rc_menu_open; then echo "on menu"; return 0; fi
  w=$(rc_state)
  if [ "$w" != unknown ]; then echo "$w screen"; return 0; fi
  r=$(rc_record_get)
  if [ -n "$r" ]; then echo "$r record"; else echo "unknown none"; fi
}
# rc_read: rc <name> state. Read-only: prints the state word, then a note when it didn't come from a banner line ("(menu open)",
# "(last set by remote-session)"), and returns 0 (on), 1 (off) or 2 (unknown); a session that isn't running
# prints missing and returns 4. It sends nothing to the session, so it works whether the session is idle or busy
rc_read() {
  local st w src
  st=$(state)
  [ "$st" != missing ] || { echo missing; return 4; }
  read -r w src <<<"$(rc_resolve)"
  case $src in menu) echo "$w (menu open)" ;; record) echo "$w (last set by remote-session)" ;; *) echo "$w" ;; esac
  case $w in on) return 0 ;; off) return 1 ;; *) return 2 ;; esac
}
# rc_give_up <message>: rc_switch's way out once it has sent /remote-control and gave up waiting. A menu or dialog left open may swallow the
# session's next turn, so with one open it presses Escape once, waits up to 5s for it to close, and says so in the failure line.
rc_give_up() {
  local i
  if dialog_open || rc_menu_open; then
    tm send-keys -t "=$S:" Escape
    for i in $(seq 1 20); do dialog_open || rc_menu_open || break; sleep 0.25; done
    if dialog_open || rc_menu_open; then fail "$1; pressed Escape, and the menu or dialog is still open 5s after it; read it with screen"; fi
    fail "$1; pressed Escape and it closed"
  fi
  fail "$1"
}
# rc_disconnect <message>: from the open /remote-control menu, move the pointer to the "Disconnect this session" line by reading the
# screen between keys, press Enter, and succeed (say <message>, exit 0) only when the screen shows the disconnected line
rc_disconnect() {
  local i sel p
  # no fixed number of keys: look at the pointer before each Up
  for i in 1 2 3 4; do
    sel=$(rc_selected)
    [ "$sel" != "Disconnect this session" ] || break
    [ -n "$sel" ] || { tm send-keys -t "=$S:" Escape; fail "the menu is open but the selected line can't be read; pressed Escape and left Remote Control as it was"; }
    tm send-keys -t "=$S:" Up
    for p in $(seq 1 20); do [ "$(rc_selected)" != "$sel" ] && break; sleep 0.1; done
  done
  [ "$(rc_selected)" = "Disconnect this session" ] || { tm send-keys -t "=$S:" Escape; fail "couldn't move the menu's pointer to 'Disconnect this session'; pressed Escape and left Remote Control as it was"; }
  tm send-keys -t "=$S:" Enter
  for i in $(seq 1 40); do
    # the menu gone, the screen's latest word off, and the disconnected line drawn (an older one, higher up, is not enough: rc_state reads the last)
    if ! rc_menu_open && [ "$(rc_state)" = off ] && rc_disconnected_line; then rc_record_set off; say "$1"; exit 0; fi
    sleep 0.25
  done
  rc_give_up "pressed Enter on 'Disconnect this session', but the screen never showed 'Remote Control disconnected.'"
}
# rc_close_menu [suffix]: press Escape on the open menu and wait up to 5s for it to close; the suffix ends the failure line
rc_close_menu() {
  local i
  tm send-keys -t "=$S:" Escape
  for i in $(seq 1 20); do rc_menu_open || break; sleep 0.25; done
  ! rc_menu_open || fail "the Remote Control menu is still open 5s after Escape; read it with screen${1:-}"
}
# rc_seen: what the screen alone says about Remote Control, for a failure line: on, off, unknown or still connecting. Never
# the record: a switch that wasn't confirmed must not be reported off unless the screen says so
rc_seen() {
  if rc_menu_open; then echo on
  elif grep -q ' · /rc connecting' <<<"$(pane)"; then echo "still connecting"
  else rc_state; fi
}
# rc_ready: take the typing lock back and wait up to 3s for an idle session with no dialog and an empty box; 1 when it isn't
# so (the lock is then still held, if it was had; the exit releases it)
rc_ready() {
  local i
  type_lock send || return 1
  for i in $(seq 1 12); do
    [ "$(state)" = idle ] && ! dialog_open && [ -z "$(draft_text)" ] && return 0
    sleep 0.25
  done
  return 1
}
# rc_switch <on|off> <title>: switch the session's Remote Control the way an owner does by hand. It acts only on an idle session
# with an empty prompt, and answers with idle's words and codes for any other state, sending nothing. Already in the asked
# state: exit 0, nothing sent. The current state comes from rc_resolve: an open menu (on), else the screen, else the record of the last
# switch. An open menu is acted on, not refused: off takes the Disconnect path from it, on closes it (it was on already). off with
# the state from a record or unknown (no screen line) sends /remote-control, since a record can be stale after a hand switch: a menu opening means it was on (Disconnect from it); the screen saying it is active
# means it was off and is on now, so /remote-control again and Disconnect from the menu. Any other dialog: exit 9.
# off sends /remote-control, moves the pointer to the "Disconnect this session" line by reading the screen between keys, presses
# Enter and succeeds only when the screen shows the disconnected line.
# on with a title sends /rename <title>, looks again (idle, no dialog, empty box, else exit 5 with nothing more typed), then sends
# /remote-control under that same lock; with no title only /remote-control. Nothing ever follows /remote-control: Claude Code 2.1.347
# and later send it to the session as a prompt. A menu opening means it was on already: Escape, and exit 0. Every failure after
# /remote-control was typed says what the screen reads.
rc_switch() {
  local want=$1 title=$2 st cur src i p
  type_lock send || busy_typing
  st=$(state)
  # state() reads the open Remote Control menu as dialog (dialog_open includes rc_menu_open): that one dialog goes on to the menu branch below, any other still stops here
  case $st in idle) ;; dialog) rc_menu_open || { echo dialog; exit 9; } ;; *) echo "$st"; exit "$(code "$st")" ;; esac
  if rc_menu_open; then
    if [ "$want" = on ]; then rc_close_menu; say "Remote Control is already on (its menu was open; closed it)"; exit 0; fi
    rc_disconnect "Remote Control is off (its menu was open)"
  fi
  if dialog_open; then echo dialog; exit 9; fi
  [ -z "$(draft_text)" ] || { echo typed; exit 6; }
  read -r cur src <<<"$(rc_resolve)"
  # "already off" stands only when the screen said it: a record of off can be wrong (switched on by hand since), and a false "already off" leaves it reachable
  [ "$cur" != "$want" ] || { [ "$want" = off ] && [ "$src" = record ]; } || { say "Remote Control is already $want"; exit 0; }
  QUEUED="" COMMAND=""
  if [ "$want" = on ]; then
    local named="" why
    if [ -n "$title" ]; then
      paste_prompt "/rename $title"
      [ -z "$QUEUED" ] || fail "a turn started, so /rename is queued and the name isn't set yet; Remote Control was not switched on"
      rc_ready || fail "the name is set, but Remote Control was not switched on: the session wasn't idle with an empty prompt and no dialog, or another remote-session is typing into it; read it with screen"
      named="; the name is set"
    fi
    # in a subshell, so that a paste that fails still gets the screen's reading; it lets the lock go itself when it works
    why=$(paste_prompt "/remote-control" 2>&1) || fail "${why#remote-session: }$named; the screen says Remote Control is $(rc_seen)"
    type_unlock
    for i in $(seq 1 60); do
      if rc_menu_open; then
        rc_close_menu "$named; the screen says Remote Control is on"
        rc_record_set on; say "Remote Control was already on; left it on"; exit 0
      fi
      p=$(pane)
      # " · /rc connecting…" reads on to rc_state, but a connection that is still starting can fail ("/rc failed"): wait it out
      [ "$(rc_state)" = on ] && ! grep -q ' · /rc connecting' <<<"$p" && { rc_record_set on; say "Remote Control is on"; exit 0; }
      # under token auth Remote Control can't start; the banner says "/rc failed" (as start reads it)
      grep -q '/rc failed' <<<"$p" && fail "Remote Control didn't start: the screen shows '/rc failed' (it needs a full claude.ai login, not a token login); read it with screen$named; the screen says Remote Control is $(rc_seen)"
      sleep 0.25
    done
    # the screen is read before rc_give_up's Escape closes anything
    rc_give_up "sent /remote-control, but the screen shows neither Remote Control on nor its menu after 15s$named; the screen says Remote Control is $(rc_seen)"
  fi
  paste_prompt "/remote-control"
  if [ "$src" != screen ]; then
    # no screen line, so the state is a record (a hand switch since may have made it stale) or unknown: /remote-control tells. A menu means it was on; "/remote-control is active" means it was off and is on now
    for i in $(seq 1 40); do rc_menu_open && break; [ "$(rc_state)" = on ] && break; sleep 0.25; done
    if rc_menu_open; then rc_disconnect "Remote Control was on; it is off now"; fi
    [ "$(rc_state)" = on ] || rc_give_up "sent /remote-control, but the screen shows neither its menu nor Remote Control on within 10s"
    # wait out " · /rc connecting…" as the on path does: a second /remote-control while it connects may not open the menu
    for i in $(seq 1 60); do grep -q ' · /rc connecting' <<<"$(pane)" || break; sleep 0.25; done
    paste_prompt "/remote-control"
    for i in $(seq 1 40); do rc_menu_open && break; sleep 0.25; done
    rc_menu_open || rc_give_up "Remote Control was off and is on now; sent /remote-control again, but its menu didn't open within 10s"
    rc_disconnect "Remote Control was off: switched on for a moment and back off"
  fi
  for i in $(seq 1 40); do rc_menu_open && break; sleep 0.25; done
  rc_menu_open || rc_give_up "sent /remote-control, but its menu didn't open within 10s"
  rc_disconnect "Remote Control is off"
}
# draft_hash: sha256 of the draft with its whitespace removed (the pane wraps it), for the first-seen record; never the text.
# The whitespace is dropped on purpose, as idle's compare with <name>.pending drops it: the pane wraps a long draft, and a
# wrap must not read as a change
draft_hash() { draft_text | tr -d '[:space:]' | { sha256sum 2>/dev/null || shasum -a 256; } | cut -d' ' -f1; }
# draft_seen <hash>: when this exact draft was first seen, in epoch seconds, recording it now if it is new, changed or stale. The record
# is <name>.draft, "<sha256> <epoch> <submit count>" with mode 600, beside <name>.pending; a changed draft restarts the clock. An empty
# box deletes it (draft_gone), so an identical draft typed later starts a new clock
draft_seen() {
  local f=$STATE/${S#rs-}.draft h=$1 at oh hs cur now; now=$(date +%s)
  # the witness: how many UserPromptSubmit lines the session's events file holds. A submitted draft adds one (however
  # unwatched), and a draft sitting in the box adds none, so a changed count means the draft was submitted since the
  # note, and the note starts again. (The pane's scrollback length is no witness: Claude Code runs on the alternate
  # screen, so it is always 0.) With no events file the count can't be read and the note never holds: clear refuses first
  cur=$(submits)
  if [ -f "$f" ] && read -r oh at hs < "$f" && [ "$oh" = "$h" ] && [[ $at =~ ^[0-9]+$ ]] && [ -n "$cur" ] && [ "${hs:-}" = "$cur" ]; then echo "$at"; return 0; fi
  ( umask 077; printf '%s %s %s\n' "$h" "$now" "$cur" > "$f.$$" ) && mv -f "$f.$$" "$f"; echo "$now"
}
# submits: the count of UserPromptSubmit lines in this session's events file; nothing when there is no events file
submits() { [ -f "$EV" ] || return 0; grep -c ' UserPromptSubmit$' "$EV" 2>/dev/null || true; }
draft_gone() { rm -f "$STATE/${S#rs-}.draft"; }
# own_leftover: clear the box when it holds the text a lost Enter stranded there (the one recorded in <name>.pending),
# and only then. Any other text in the box is the owner's draft and stays.
# debt: a text Claude shows as a "[Pasted text" placeholder is matched by that prefix alone, so an owner's own paste
# typed right after a lost Enter would be cleared with it; upgrade: remote-session-state-redesign
own_leftover() {
  local pend=$STATE/${S#rs-}.pending box i; [ -f "$pend" ] || return 0
  box=$(input_text | grep -vxF 'Press up to edit queued messages' | tr -d '[:space:]')
  # Ctrl-C would interrupt a running turn, so a busy session cannot clear the text. A send to it is refused while the
  # text is still there, rather than pasted after it (the two would go in as one message)
  if [ "$(state)" = busy ]; then
    [ -n "$box" ] && { [[ $box == "$(tr -d '[:space:]' < "$pend")"* ]] || [[ $box == "[Pastedtext"* ]]; } \
      && fail "${S#rs-} is busy and an earlier send's text is still in its prompt box; wait for idle, then send again, which clears it"
    rm -f "$pend"; return 0
  fi
  if [ -n "$box" ] && { [ "$box" = "$(tr -d '[:space:]' < "$pend")" ] || [[ $box == "[Pastedtext"* ]]; }; then
    for i in 1 2; do [ -n "$(input_text)" ] || break; tm send-keys -t "=$S:" C-c; sleep 0.5; done
    say "cleared the text an earlier send left in the box"
  fi
  rm -f "$pend"
}

# send_into <name> <text>: send's checks and paste, all under the typing lock, so none of them is stale by the paste
send_into() {
  local st draft
  type_lock send || busy_typing
  ! claude_suspended || fail "$(suspended_why "$1")"
  st=$(state)
  case $st in
    missing) explain_missing "$1"; fail "$1 is missing" ;;
    exited) fail "$1 is exited" ;;
    permission) fail "$1 is at a permission prompt, where a paste and Enter would answer it; read it with screen, then approve or deny" ;;
  esac
  # exit 9, not fail's 5: a caller tells a dialog (read it, or stop) from a refusal it cannot act on
  if [ "$st" = dialog ] || dialog_open; then echo "remote-session: $1 has a dialog open (a /help, a menu); read it with screen, or stop" >&2; exit 9; fi
  own_leftover
  # text already in the box is the owner's draft (or a message put back by an interrupt): a paste would join it, and the
  # Enter after it would send both. Claude's own hint "Press up to edit queued messages" fills the box while a message is
  # queued, and a busy session takes more queued messages, so that line is not a draft. The failure says how long the draft
  # is, not what it says: the text is the owner's, and a caller may log this line
  draft=$(draft_text); [ -z "$draft" ] || fail "$1 has a draft in its prompt box ($(printf %s "$draft" | wc -c | tr -d ' ') bytes); a paste would join it and the Enter would send both. Read it with screen, or ask the owner to clear it"
  draft_gone   # the box is empty, so no draft's first-seen note is still true
  QUEUED="" COMMAND=""; asked_write "$2"; paste_prompt "$2"
}

# reload_pane: /reload-plugins into the claude in the pane PT (session $S, hook log $EV, /dev/null for a session
# remote-session didn't start), only while it is idle with an empty prompt: never over a draft, into a dialog or
# mid-turn. A box holding only /reload-plugins, once or more, is a reload's own leftover and is cleared. Sets RL to "reloaded", "skipped (why)" or "unconfirmed". A session whose reload can't be seen is never typed
# into twice: it reports unconfirmed and the caller looks at the screen. Confirmed by a new "Reloaded" on the screen
# (the slash command fires no hook). A session with no hook log is read by its screen alone, so one that has not yet
# finished a turn reads busy and is skipped.
# debt: "Reloaded" is Claude Code's wording (2.1.296); a screen where an old one scrolls off as the new one lands reads unconfirmed
reload_pane() {
  type_lock reload skip || { RL="skipped (another remote-session is typing into it)"; return 0; }
  reload_typing
  type_unlock
}
# reload_line <label> <stderr file>: isolate one batch pane's failure, and keep successful warnings out of its status line.
reload_line() {
  local label=$1 errors=$2 RL="" reason line_rc=0
  # fail exits in the subshell, so one pane's refusal cannot end the batch.
  if RL=$(reload_pane 2>"$errors" && echo "$RL"); then
    cat "$errors" >&2
  else
    reason=$(cat "$errors"); [ -z "$reason" ] || RL=$reason
    [ -n "$RL" ] || RL="failed (the paste was refused; nothing typed)"
    line_rc=5
  fi
  echo "$label: $RL"; [[ $RL == unconfirmed* ]] && line_rc=5
  return "$line_rc"
}
# reload_typing: reload_pane's body, run with the typing lock held; it lets go once the Enter is sent
reload_typing() {
  local st before i
  claude_suspended && { RL="skipped (Claude is suspended)"; return 0; }
  if [ -f "$EV" ]; then st=$(state)
  elif at_prompt; then st=permission
  elif limit_shown; then st=limit
  else st=$(screen_state); fi
  case $st in idle) ;; permission) RL="skipped (at a permission prompt)"; return 0 ;; dialog) RL="skipped (a dialog is open; retry later)"; return 0 ;; busy) RL="skipped (busy; retry later)"; return 0 ;;
    *) RL="skipped ($st)"; return 0 ;; esac
  dialog_open && { RL="skipped (a dialog is open; retry later)"; return 0; }
  ! own_reloads || clear_reloads || true
  [ -z "$(input_text)" ] || { RL="skipped (a draft is in the prompt; retry later)"; return 0; }
  before=$(pane | grep -c Reloaded)
  put /reload-plugins
  # a slow host takes a moment to draw the paste: look every 0.1s for up to 30s of the clock (not a count of polls, which stretch under load) while the box is empty or holds a leading part
  # of the text (still drawing); text that is neither gives up once the same text has stood for 1s (10 polls), so a one-frame
  # redraw is ridden out and a person's typing is not waited on
  # debt: 30s and 1s are guesses; the slowest draw measured was 0.9s at load 30 (2026-11-17, fake claude on a Linux host). Upgrade: wait on the paste's own event, if Claude Code ever gives one
  local seen="" same=0 box end=$((SECONDS + 30))
  while [ "$SECONDS" -lt "$end" ]; do
    sleep 0.1; box=$(input_text); [ "$box" = /reload-plugins ] && break
    case /reload-plugins in "$box"*) same=0 ;; *) if [ "$box" = "$seen" ]; then same=$((same + 1)); [ "$same" -lt 10 ] || break; else same=0; fi ;; esac
    seen=$box
  done
  # someone typing in the pane since the check would have their text sent along: Enter only on exactly what was pasted
  box=$(input_text)
  if [ "$box" != /reload-plugins ] && own_reloads && clear_reloads; then RL="unconfirmed (/reload-plugins was not in the box just once; cleared it, nothing sent)"; return 0; fi
  [ "$box" = /reload-plugins ] || { RL="unconfirmed (someone typed during the reload; /reload-plugins left in the box, not sent) box=[$(printf %s "$box" | head -c 200 | tr '\n' '|')]"; return 0; }
  tm send-keys -t "${PT:-=$S:}" Enter
  type_unlock
  for i in $(seq 1 80); do sleep 0.25; [ "$(pane | grep -c Reloaded)" -gt "$before" ] && { RL=reloaded; return 0; }; done
  RL="unconfirmed (typed once, not again; read it with screen)"
}

