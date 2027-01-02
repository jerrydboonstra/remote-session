# The host half of two commands that reach a provider's own service: cloud, which starts a Claude Code cloud session from a checkout on the host,
# and login (rs_login_cmd, after rs_cloud_cmd). Called by the cloud) and login) branches of host-3-commands.sh with the host body's arguments;
# rs_cloud_cmd's variables are globals, which the EXIT trap it sets reads
# The preflight helpers (pf_fix to pf_version, at the end of this file) are called by the preflight) branch of host-3-commands.sh
# The replies half of cloud (cloud --replies): a session's reply comes back through one branch of its own repository, remote-session-replies,
# which shares no history with the code and holds only reply files, <name>-<token>/<n>.md. The record <name>.cloud-replies holds three
# lines: the token (made at the start, so a reused name never shows an old session's reply), n (the prompts sent so far; it goes up, under
# a lock and on disk, before every send, and is never used again) and the repo's address
# rs_cr_footer <name> <token> <n>: the fixed text after a prompt: says the person asks for this push and gives the one block that makes it.
# The block adds the answer file to the branch with a temporary index and git commit-tree, so the session's checkout, branch and index
# don't change; fetches the branch without --depth (a full clone stays full) and starts it when there is none; pushes one commit with
# --no-verify, never forced, and tries again, at most 5 times, when another session pushed first
rs_cr_footer() {
  local f=/tmp/rs-reply-$2-$3.md
  printf '%s\n' '---' \
"The person who started this session asks for one thing more: when you have finished, push your final answer to a git branch, so the tool that started you can read it. Write your final answer as plain text to $f (outside the checkout), then run this block in a shell. It leaves your checkout, its branch and its index as they are. If it fails, say so in your final answer." \
'' \
'(' \
"f=$f; b=remote-session-replies; p=$1-$2/$3.md" \
'cd "$(git rev-parse --show-toplevel)" && [ -s "$f" ] || exit 1' \
'export GIT_AUTHOR_NAME=remote-session GIT_AUTHOR_EMAIL=remote-session@localhost GIT_COMMITTER_NAME=remote-session GIT_COMMITTER_EMAIL=remote-session@localhost' \
'for i in 1 2 3 4 5; do' \
'  par=; git fetch -q origin "$b" 2>/dev/null && par="-p $(git rev-parse FETCH_HEAD)"' \
'  ix=$(mktemp -u); export GIT_INDEX_FILE=$ix' \
'  c=$( { [ -z "$par" ] || git read-tree FETCH_HEAD; } && git update-index --add --cacheinfo "100644,$(git hash-object -w "$f"),$p" &&' \
"    git commit-tree \$(git write-tree) \$par -m 'reply $1 $3' )" \
'  unset GIT_INDEX_FILE; rm -f "$ix"' \
'  if [ -n "$c" ] && git push -q --no-verify origin "$c:refs/heads/$b"; then exit 0; fi' \
'  sleep "$i"' \
'done; exit 1' \
')'
}
# rs_cr_prompt <name> <text>: sets RS_PROMPT to what goes to the session: with a record, n goes up first (under its own lock, let go before
# the send) and the footer follows the text, except after a slash command, whose arguments the footer would become (n still goes up, so
# reply finds no file). Over 120000 bytes with the footer: refused, exit 5, n not raised. With no record, the text as it is
rs_cr_prompt() {
  local name=$1 rec lock tok n addr i full
  RS_PROMPT=$2; rec=$STATE/$name.cloud-replies; lock=$STATE/typing/cloud-replies-$name
  [ -f "$rec" ] || return 0
  mkdir -p "$STATE/typing" || fail "couldn't make $STATE/typing"
  for i in $(seq 1 100); do
    mkdir "$lock" 2>/dev/null && break
    # a lock older than a minute is a dead call's
    [ -z "$(find "$lock" -maxdepth 0 -mmin +1 2>/dev/null)" ] || rmdir "$lock" 2>/dev/null || true
    [ "$i" -lt 100 ] || fail "another send to $name holds its reply counter; try again"
    sleep 0.1
  done
  { IFS= read -r tok; IFS= read -r n; IFS= read -r addr; } < "$rec" 2>/dev/null
  [[ $n =~ ^[0-9]+$ ]] && [[ $tok =~ ^[A-Za-z0-9]+$ ]] || { rmdir "$lock"; fail "$rec is not a reply record; stop $name and start it again"; }
  n=$((n + 1)); full=$2
  [[ $2 == /* ]] || full=$2$'\n\n'$(rs_cr_footer "$name" "$tok" "$n")
  if [ "$(printf %s "$full" | wc -c | tr -d ' ')" -gt 120000 ]; then rmdir "$lock"; fail "the prompt with the reply footer is over 120000 bytes; nothing was sent"; fi
  printf '%s\n%s\n%s\n' "$tok" "$n" "$addr" > "$rec.$$" && mv -f "$rec.$$" "$rec" || { rmdir "$lock"; fail "couldn't write $rec"; }
  rmdir "$lock"; RS_PROMPT=$full
}
# rs_tmp: the temporary folder, with no trailing slash
rs_tmp() { local t=${TMPDIR:-/tmp}; printf '%s' "${t%/}"; }
# rs_cr_public <address>: warns on stderr when GitHub serves the repo to someone not signed in, and says when it can't tell. git ls-remote
# over https from an empty folder with an empty home, no system, user or environment git settings and no password helper, for at most 10s
rs_cr_public() {
  local d out rc=0 or=${1#https://github.com/}; or=${or%.git}
  d=$(mktemp -d "$(rs_tmp)/rs-pub.XXXXXX") || { echo "remote-session: could not tell whether $or is public: anyone who can read the repo can read this session's replies" >&2; return 0; }
  out=$(cd "$d" && bounded 10 env -u GIT_CONFIG_COUNT -u GIT_CONFIG_PARAMETERS -u GIT_CONFIG -u GIT_DIR -u GIT_WORK_TREE -u GIT_NAMESPACE -u GIT_OBJECT_DIRECTORY -u GIT_INDEX_FILE -u GIT_ASKPASS -u SSH_ASKPASS HOME="$d" XDG_CONFIG_HOME="$d" \
    GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 GIT_HTTP_LOW_SPEED_LIMIT=1000 GIT_HTTP_LOW_SPEED_TIME=10 \
    git -c credential.helper= ls-remote -q "$1" HEAD </dev/null 2>&1) || rc=$?
  rm -rf "$d"
  if [ "$rc" = 0 ]; then echo "remote-session: $or is public: anyone can read this session's replies" >&2
  elif grep -qiE 'could not read Username|Authentication failed|Repository not found|terminal prompts disabled|not found' <<<"$out"; then :
  else echo "remote-session: could not tell whether $or is public: anyone who can read the repo can read this session's replies" >&2; fi
}
rs_cloud_cmd() {
  sess "$1"; dir=$2 prompt=$3 clone=$4 github=$5 label=${6:-$1} never=${7:-} model=${8:-} replies=${9:-}
  # always named by the caller: a cloud session must never run on the account's default model
  [ -n "$model" ] || fail "cloud needs a model (--model); there is no default"
  runs_folder
  case $dir in /*) d=$dir ;; *) d=$RUNS/$dir ;; esac
  d=$(canon "$d")
  [[ $d == "$RUNS"/* ]] || fail "$d is outside $RUNS"
  [ -f "$CF" ] && fail "$1 already names a cloud session ($(cloud_url)); stop it first"
  tm has-session -t "=$S" 2>/dev/null && fail "$1 is already running; stop it first"
  no_other "$1"
  # a record an earlier start left goes before every start of the name, with or without --replies
  rm -f "$STATE/$1.cloud-replies"
  # repos named in the caller's never-github list must not reach GitHub; refuse them wherever they could
  # come in: by text in the clone URL, the origin or --github, and by content (a listed root commit)
  # Normalize once for both parsers. surrogateescape keeps stray Latin-1 bytes distinct from valid UTF-8,
  # so trimming a standalone a0 never cuts a UTF-8 letter such as c3 a0 (a with a grave accent).
  never=$(printf '%s' "$never" | python3 -I -c '
import sys
text = sys.stdin.buffer.read().decode("utf-8-sig", "surrogateescape").replace("\r\n", "\n").replace("\r", "\n")
entries = [line.split("#", 1)[0].strip(" \t\v\f\u00a0\udca0") for line in text.split("\n")]
sys.stdout.buffer.write("\n".join(entries).encode("utf-8", "surrogateescape"))
') || fail "could not normalize never-github on this host"
  # a text line, like a root line below, is read past an inline # comment and the spaces (a CR included) around it, so
  # "project-a # the private repo" refuses project-a rather than standing as a pattern nothing matches
  # C on the read: bash 5.2 in UTF-8 reads a newline into a stray byte before it, and a name is lost
  nogh() { local w; shopt -s nocasematch; while LC_ALL=C IFS= read -r w; do w=${w%%#*}; w=${w#"${w%%[![:space:]]*}"}; w=${w%"${w##*[![:space:]]}"}
    [ -n "$w" ] && [[ $1 == *"$w"* ]] && fail "$1 matches '$w' in never-github, which never goes to GitHub"; done <<<"$never"; shopt -u nocasematch; }
  # a root line is a full sha, read past spaces, a CR and an inline # comment so a stray one can't void it.
  # A shallow checkout's roots are its shallow boundary, not the repo's, so with any root listed it is
  # refused; every local ref counts, not only HEAD
  roots=$(export LC_ALL=C; sed 's/#.*//; s/[[:space:]]//g' <<<"$never" | tr A-F a-f | grep -xE '[0-9a-f]{40}' || true)
  noroot() {
    local r; [ -n "$roots" ] || return 0
    [ "$(git -C "$d" rev-parse --is-shallow-repository)" = false ] || fail "$d is a shallow checkout, so its root commit can't be checked against never-github; use a full clone"
    for r in $(git -C "$d" rev-list --max-parents=0 --all); do grep -qxF "$r" <<<"$roots" && fail "$d has root commit $r, which never-github lists: that repo never goes to GitHub"; done; return 0; }
  nogh "$clone"; nogh "$github"
  # a folder this call clones is removed again if anything fails before the session starts, so a retry
  # with the same --clone and --github isn't refused as an existing checkout
  # the same trap removes a reply record a failed start made
  cloned="" crec=""; trap '[ -z "$cloned" ] || rm -rf -- "$cloned"; [ -z "$crec" ] || rm -f -- "$crec"' EXIT
  if [ -d "$d/.git" ]; then
    # --github rewrites origin, so only on a folder this call clones: an existing checkout (a reviewer's,
    # say) would have its origin pointed at GitHub for good, and its next push would go there
    [ -z "$github" ] || fail "$d is already a checkout (origin $(git -C "$d" config --get remote.origin.url)); --github applies only to a folder this call clones with --clone"
    [ -z "$clone" ] || fail "$d is already a checkout; drop --clone to use it as it is"
  else
    [ -n "$clone" ] || fail "$d is not a git checkout; pass --clone URL"
    [ -e "$d" ] && fail "$d exists but isn't a git checkout"
    # say git's own reason; never wait on a credential prompt
    cloned=$d; err=$(GIT_TERMINAL_PROMPT=0 git clone -q "$clone" "$d" </dev/null 2>&1) || {
      why=$(grep -v '^[[:space:]]*$' <<<"$err" | tail -2 | tr '\n' ' ')
      # the host has no GitHub login (the cloud side does), so a private GitHub repo can't be cloned here
      if [[ $clone =~ ^(https://|ssh://)?([^@/]*@)?github\.com[:/]([^/]+)/([^/]+)$ ]]; then
        gh="https://github.com/${BASH_REMATCH[3]}/${BASH_REMATCH[4]%.git}"
        fail "git clone $clone failed: ${why}This host has no GitHub credentials (none are needed for cloud), so it can't clone a private GitHub repo. Clone from a copy it can reach instead, such as a git server of your own over ssh, and point the session at GitHub: --clone <that url> --github $gh"
      fi
      fail "git clone $clone failed: $why"; }
  fi
  # the URL as configured, not as this host rewrites it: a url.insteadOf that sends GitHub https origins
  # over ssh here (a host's own deploy keys) doesn't change what the cloud side clones
  o=$(git -C "$d" config --get remote.origin.url) || fail "$d has no origin"
  nogh "$o"
  git -C "$d" rev-parse -q --verify HEAD >/dev/null || fail "$d has no commit to seed from"
  noroot
  # every check on the clone has passed before origin changes
  [ -n "$github" ] && { git -C "$d" remote set-url origin "$github" || fail "couldn't set origin"; o=$github; }
  # --cloud clones the origin on GitHub's side
  [[ $o == https://github.com/* ]] || fail "origin is $o; a cloud session needs an https://github.com/ origin (pass --github with --clone)"
  # --ref pins the start to that GitHub clone, at the branch checked out here (HEAD's commit when
  # detached) as GitHub has it. Without it, a start that can't use the GitHub repo (the GitHub App not
  # set up for it, a failed preflight) silently uploads this folder's commits instead, and that session
  # has no origin, so it can't push its results (seen 2026-10-03). With it, claude refuses and says why.
  prompt_sent=$prompt
  if [ -n "$replies" ]; then
    # only an address the caller can fetch from: the same form reply accepts
    [[ $o =~ ^https://github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || fail "origin is $o; cloud --replies needs https://github.com/<owner>/<repo>"
    rs_cr_public "$o"
    mkdir -p "$STATE" || fail "couldn't make $STATE"
    crec=$STATE/$1.cloud-replies
    printf '%s\n0\n%s\n' "$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')" "${o%.git}" > "$crec" || fail "couldn't write $crec"
    rs_cr_prompt "$1" "$prompt"; prompt_sent=$RS_PROMPT
  fi
  ref=$(git -C "$d" symbolic-ref -q --short HEAD || git -C "$d" rev-parse HEAD)
  trust "$d"
  mkdir -p "$STATE"; keep600 "$STATE/$1.prompt" "$prompt_sent"; printf '%s' "$label" > "$STATE/$1.label"; printf '%s' "$model" > "$STATE/$1.model"; printf '%s' "$ref" > "$STATE/$1.ref"
  # claude --cloud refuses to run without a terminal, so it runs in a pane that outlives it
  tm new-session -d -s "$S" -x 200 -y 50 -c "$d" \
    "$(cd_or_gone "$d" 'echo RS-EXIT=5; ')${scrub}DISABLE_AUTOUPDATER=1 claude -n \"\$(cat $STATE/$1.label)\" --model \"\$(cat $STATE/$1.model)\" --ref \"\$(cat $STATE/$1.ref)\" --cloud \"\$(cat $STATE/$1.prompt)\"; echo RS-EXIT=\$?; sleep 300" </dev/null >/dev/null 2>&1
  for i in $(seq 1 240); do
    sleep 0.5; p=$(tm capture-pane -p -J -t "=$S:" -S -200 2>/dev/null)
    grep -q 'RS-EXIT=' <<<"$p" && break
    grep -qiE 'trust the files|Yes, I trust' <<<"$p" && break
  done
  tm kill-session -t "=$S" 2>/dev/null
  url=$(grep -oE 'https://claude\.ai/code/session_[A-Za-z0-9]+' <<<"$p" | head -1)
  rm -f "$STATE/$1.label" "$STATE/$1.model" "$STATE/$1.ref"
  [ -n "$url" ] && grep -q 'RS-EXIT=0' <<<"$p" || rm -f "$STATE/$1.prompt"
  [ -n "$url" ] && grep -q 'RS-EXIT=0' <<<"$p" || fail "no cloud session: $(grep -v '^[[:space:]]*$' <<<"$p" | tail -5 | tr '\n' ' ')"
  echo "${url##*/} $url $d" > "$CF"; cloned="" crec=""
  say "started cloud $1: $url"
}
# rs_login_cmd: the login command's host half: sign a provider's CLI in on this host, with the owner finishing the sign-in. Called by the
# login) branch of host-3-commands.sh with the host body's arguments: <name> <action> [<provider>] [<line>]. The pane is the tmux
# session rs-login-<name>, in the account's own home. The credential files are never read, copied or moved here, and the code
# the owner pastes is typed into the pane and written nowhere: no file, no log, no events file
rs_login_cmd() {
  local name=$1 action=$2 prov=${3:-} line=${4:-} rec scr url code i end st was="" made="" now="" nowm="" mine=0
  sess "login-$name"; rec=$STATE/$S.provider
  # the record is the provider on line 1 and, on line 2, the server's pid and the id and start time of the tmux session the sign-in
  # made. The name alone says nothing: an ordinary session may hold it. mine=1 only when the running session is the one the record
  # names. was and made keep the two lines as read here: nothing below reads the record to choose what to act on
  { IFS= read -r was; IFS= read -r made; } 2>/dev/null < "$rec" || :
  local who='#{pid}/#{session_id}/#{session_created}'
  # a one-line record is an older version's: it can't say whose session holds the name, so nothing is typed, killed or removed
  case $was in claude|codex)
    if [ -z "$made" ] && tm has-session -t "=$S" 2>/dev/null; then
      fail "an older version of remote-session (before 0.9.0) wrote the record for $S, so this version can't tell whether that session is the sign-in or someone's ordinary work. Look at it first. Only if it is the old sign-in, close it by running this on the host: tmux ${SOCK:+-L $(printf %q "$SOCK") }kill-session -t '=$S' (if it is anything else, use another name instead)."
    fi ;;
  esac
  [ -n "$made" ] && [ "$made" = "$(tm display-message -p -t "=$S:" "$who" 2>/dev/null)" ] && mine=1
  case $action in
    start)
      case $prov in claude|codex) ;; *) fail "login takes claude or codex: '$prov'" ;; esac
      if tm has-session -t "=$S" 2>/dev/null; then
        [ "$mine" = 1 ] || fail "$S is already running and isn't a sign-in this command can act on; use another name"
        fail "$S is already running; finish it with 'login $name --check', which closes it"
      fi
      mkdir -p "$STATE" || fail "couldn't make $STATE"
      local c="claude auth login"; [ "$prov" = codex ] && c="codex login --device-auth"
      # the login shell finds the provider's binary; the shell then waits, so a login that ends fast leaves its last words on the screen
      made=$(tm new-session -d -P -F "$who" -s "$S" -x 200 -y 50 -c "$HOME" "${scrub}bash -lc $(printf %q "$c"); echo \"login exited: \$?\"; exec sleep 600" </dev/null 2>/dev/null) ||
        fail "couldn't make the tmux session $S"
      # the session is the lock: the record is written only by the call that made it, so a loser of a race touches nothing of the winner's
      { [ -n "$made" ] && printf '%s\n%s\n' "$prov" "$made" > "$rec"; } || { tm kill-session -t "=$S" >/dev/null 2>&1; fail "couldn't write $rec"; }
      end=$((SECONDS + ${RS_LOGIN_WAIT:-45})); url="" code=""
      while [ "$SECONDS" -lt "$end" ]; do
        # -J joins a wrapped address into one line
        scr=$(tm capture-pane -p -J -t "=$S:" 2>/dev/null) || break
        url=$(grep -oE 'https?://[^[:space:]]+' <<<"$scr" | head -1)
        code=$(grep -oE '(^|[[:space:]])[A-Z0-9]{4}-[A-Z0-9]{4,5}([[:space:]]|$)' <<<"$scr" | head -1 | tr -d '[:space:]')
        if [ "$prov" = claude ]; then [ -n "$url" ] && grep -q 'Paste code here' <<<"$scr" && break
        else [ -n "$url" ] && [ -n "$code" ] && break; fi
        url="" code=""; sleep 0.5
      done
      if [ -z "$url" ]; then
        scr=$(tm capture-pane -p -J -t "=$S:" 2>/dev/null | grep -v '^[[:space:]]*$' | tail -15)
        tm kill-session -t "=$S" >/dev/null 2>&1; rm -f "$rec"
        fail "no sign-in address from $prov within ${RS_LOGIN_WAIT:-45}s; the pane ended with:"$'\n'"$scr"
      fi
      # an address or code with a control character is not one a person should be shown
      if [[ $url$code == *[[:cntrl:]]* ]]; then tm kill-session -t "=$S" >/dev/null 2>&1; rm -f "$rec"; fail "the sign-in address from $prov held a control character; nothing is shown"; fi
      say "address: $url"; [ -z "$code" ] || say "code: $code"
      say "$S is waiting; finish the sign-in in a browser${code:+, entering the code}, then: remote-session login $name $([ "$prov" = claude ] && echo '--paste (the code on stdin), then ')--check" ;;
    paste)
      tm has-session -t "=$S" 2>/dev/null || fail "$S is not running; start it with 'login $name claude'"
      [ "$mine" = 1 ] || fail "no sign-in is waiting in $S: it isn't the session a login made; nothing was typed"
      [ "$was" = claude ] || fail "$S signs $was in by device code, which takes no pasted line; finish it in the browser, then --check"
      [ -n "$line" ] || fail "nothing to paste"
      paste_safe "$line" "the pasted line"
      type_lock paste || busy_typing
      put "$line"; tm send-keys -t "=$S:" Enter; type_unlock
      # the screen and its history hold the code until the terminal is reset and its scrollback cleared, and the provider's own screen may
      # redraw after that while it is still working. So the reset waits for the state that ends it: the pane's shell says "login exited:"
      # (up to 30s); a sign-in still running then is reset anyway, and the line says so
      end=$((SECONDS + ${RS_LOGIN_PASTE_WAIT:-30})); st=""
      while [ "$SECONDS" -lt "$end" ]; do
        tm capture-pane -p -J -t "=$S:" 2>/dev/null | grep -q '^login exited:' && { st=ended; break; }
        sleep 0.25
      done
      tm send-keys -t "=$S:" -R; tm clear-history -t "=$S:"
      if [ "$st" = ended ]; then say "pasted into $S, and its sign-in has ended; check it with: remote-session login $name --check"
      else say "pasted into $S; its sign-in was still running after ${RS_LOGIN_PASTE_WAIT:-30}s, so the pane was cleared anyway and may redraw; check it with: remote-session login $name --check"; fi ;;
    check)
      st=${was:-$prov}
      case $st in claude|codex) ;; *) fail "login --check needs the provider: no login for $name is pending ('login $name claude' or 'codex' starts one)" ;; esac
      # a provider's status text may name the account: only its exit code, or for Claude the signed-in flag and method, is read
      local ok=1 m=""
      if [ "$st" = codex ]; then bounded 30 env bash -lc 'codex login status' >/dev/null 2>&1 && ok=0
      else
        m=$(bounded 30 env bash -lc 'claude auth status' 2>/dev/null) && [[ $m == *'"loggedIn": true'* ]] && ok=0
        m=$(sed -n 's/.*"authMethod": *"\([^"]*\)".*/\1/p' <<<"$m")
      fi
      # the wait may have outlasted the sign-in, and the name may be another session's now: end only the session the record named,
      # tested by the server in the same command as the kill
      if codex_valid_owner "$made"; then
        i=${made#*/}; i=${i%%/*}
        tm if-shell -F -t "$i" "#{==:$who,$made}" "kill-session -t $i" '' >/dev/null 2>&1
      fi
      if tm has-session -t "=$S" 2>/dev/null; then say "$S isn't this sign-in's session; it was left running"; fi
      # only the record this check read: a sign-in started during the wait has written its own
      # debt: compare, then remove; a record written between the two still goes. A lock over start and check would close that
      { IFS= read -r now; IFS= read -r nowm; } 2>/dev/null < "$rec" || :
      if [ "$now" = "$was" ] && [ "$nowm" = "$made" ]; then rm -f "$rec"; fi
      if [ "$ok" = 0 ]; then say "$st: signed in${m:+ ($m)}"; return 0; fi
      say "$st: not signed in"; return 1 ;;
  esac
}

# Worktree trust (start): which folder's trust a Claude start needs besides its own. Claude Code keeps folder trust by repository, not by folder
# (code.claude.com/docs/en/permissions, "Project allow rules and workspace trust"): in a linked worktree the key is the
# main checkout's, which is the first entry of `git worktree list`. start records that one only for a checkout the host's
# trusted-repos file lists; otherwise it says so and goes on.
# protected_dirs: the folders no session is given, one canonical path a line, the state folder first. Every folder check reads
# this list. Fails, printing nothing, when one can't be worked out: a short list must not pass for the whole one
protected_dirs() {
  local d c out=""
  for d in "$STATE" "$RCF" "$HOME/.ssh" "$HOME/.codex"; do
    c=$(canon "$d") && [[ $c == /* ]] || return 1
    out+=$c$'\n'
  done
  printf '%s' "$out"
}
# protected_hit <dir> [start]: prints the protected folder <dir> is, holds or sits in; 0 for a hit, 1 for none, 2 (or 127 when
# this file isn't loaded) when the list can't be read, which every caller refuses. With start, a folder strictly below
# ~/.codex/worktrees, where Codex keeps its own worktrees, passes the ~/.codex entry alone; the path compared is the resolved one
protected_hit() {
  local list p c d
  list=$(protected_dirs) && [ -n "$list" ] || return 2
  c=$(canon "$HOME/.codex"); d=$(canon "$1")
  while IFS= read -r p; do
    if [ "${2:-}" = start ] && [ "$p" = "$c" ] && [[ $d == "$c"/worktrees/?* ]]; then continue; fi
    if [[ $1 == "$p" || $1 == "$p"/* || $p == "$1"/* ]] || codex_related "$1" "$p"; then echo "$p"; return 0; fi
  done <<<"$list"
  return 1
}
# start_dir_why <dir>: where start may run: under $RUNS, or in any folder below the account's home (a caller that picks its own
# workspace, ~/proj/<repo>-worktrees/<name>), never the home folder itself, since trust on a folder counts for every folder
# under it. trust then accepts that one folder. Anywhere else is refused, and so are the protected folders (protected_dirs),
# the folders under them and the folders they are under: a session there, trusted, could rewrite what they hold. Prints why
# and returns 1 for a refused folder, else nothing. It never calls fail, so main_trust can ask it of a folder the start does
# not run in
start_dir_why() {
  local h kept p rc=0; h=$(canon "$HOME") kept=$(canon "$STATE")
  if [ "$1" = "$h" ] || [ "$1" -ef "$h" ]; then
    echo "$1 is the home folder; trust there would cover every folder under it, so start in a folder below it"
  elif [[ $1 == "$kept" || $1 == "$kept"/* || $kept == "$1"/* ]] || codex_related "$1" "$kept"; then
    echo "$1 holds remote-session's own records ($kept); a session there could rewrite them, so start in another folder"
  elif p=$(protected_hit "$1" start) || { rc=$?; false; }; then
    echo "$1 is, holds or sits in $p, a protected folder; start in another folder"
  elif [ "$rc" != 1 ]; then
    echo "$1 can't be checked: the list of protected folders can't be read; nothing is started there"
  elif [[ $1 == "$RUNS"/* || $1 == "$h"/* ]]; then
    return 0
  else
    echo "$1 is outside $h and $RUNS; start in a folder under one of them, where start accepts folder trust for that one folder"
  fi
  return 1
}
# git_in <dir> <git args>: git there, without a caller's GIT_DIR and friends, which would answer for another repository
git_in() { local d=$1; shift; env -u GIT_DIR -u GIT_WORK_TREE -u GIT_COMMON_DIR git -C "$d" "$@"; }
# dot_git_file <absolute dir>: the nearest .git at or above <dir> is a file, as a linked worktree's or a submodule's is
dot_git_file() {
  local p=$1
  while [ -n "$p" ]; do
    [ -e "$p/.git" ] && { [ -f "$p/.git" ]; return; }
    p=${p%/*}
  done
  return 1
}
# main_checkout <dir> linked|always: sets MAIN to the canonical main checkout of <dir>'s repository, or leaves it empty.
# linked answers only when <dir> is in a linked worktree, so a clone, a folder below one and a submodule get nothing;
# always is for the base clone that --workspace makes a worktree of. Empty too wherever there is no checkout to name: git
# can't read the repository or list its worktrees, a bare one, a path with a newline, or a first entry that is a git dir
# (a submodule's, or a separate one), which holds no .git. No git, or no such folder yet: empty
main_checkout() {
  MAIN=""
  local gd cm list first m
  command -v git >/dev/null 2>&1 && [ -d "$1" ] || return 0
  gd=$(git_in "$1" rev-parse --git-dir 2>/dev/null) || return 0
  if [ "$2" = linked ]; then
    # both made absolute and canonical first: below a clone's root git gives one absolute and the other as ../.git
    cm=$(git_in "$1" rev-parse --git-common-dir 2>/dev/null) || return 0
    [[ $gd == /* ]] || gd=$1/$gd
    [[ $cm == /* ]] || cm=$1/$cm
    [ "$(canon "$gd")" != "$(canon "$cm")" ] || return 0
  fi
  list=$(git_in "$1" worktree list --porcelain 2>/dev/null) || return 0
  first=${list%%$'\n\n'*}
  m=${first%%$'\n'*}; m=${m#worktree }
  # the line after the path is HEAD or bare; anything else is the rest of a path with a newline, which m would cut short
  [[ ${first#*$'\n'} == "HEAD "* && $first$'\n' != *$'\nbare\n'* && -e $m/.git ]] || return 0
  MAIN=$(canon "$m")
}
# trusted_listed <main>: a whole line of $RCF/trusted-repos, made canonical, is <main>. A # is a comment only as a line's
# first character, so a path may hold one; a line that isn't absolute is ignored; a list that can't be read is no list
trusted_listed() {
  local f=$RCF/trusted-repos l
  [ -f "$f" ] && [ -r "$f" ] || return 1
  while IFS= read -r l || [ -n "$l" ]; do
    l=${l#"${l%%[![:space:]]*}"}; l=${l%"${l##*[![:space:]]}"}
    [[ $l == /* ]] && [ "$(canon "$l")" = "$1" ] && return 0
  done < "$f"
  return 1
}
# trust_recorded <folder>: that folder's own record is true; one on a folder above doesn't count
trust_recorded() {
  python3 -I - "$1" 2>/dev/null <<'PY'
import json, os, sys
d = json.load(open(os.path.expanduser("~/.claude.json")))
sys.exit(0 if d.get("projects", {}).get(sys.argv[1], {}).get("hasTrustDialogAccepted") is True else 1)
PY
}
# start_main <start dir> <base clone or "">: sets MAIN to the main checkout this start runs in a worktree of, or empty
start_main() {
  if [ -n "$2" ]; then main_checkout "$2" always; else main_checkout "$1" linked; fi
}
# main_trust: records MAIN's trust when start may (start_dir_why) and the list
# names it. Else, with no record of its own, says so in one line and sets TRUST_ADVICE, the end of a trust prompt's failure
main_trust() {
  TRUST_ADVICE=""
  [ -n "$MAIN" ] || return 0
  local allowed="" never
  ! start_dir_why "$MAIN" >/dev/null || allowed=1
  if [ -n "$allowed" ] && trusted_listed "$MAIN"; then trust "$MAIN"; return 0; fi
  ! trust_recorded "$MAIN" || return 0
  if [ -n "$allowed" ]; then
    TRUST_ADVICE="To let start trust it, and with it every worktree of that repository, add the line $MAIN to $RCF/trusted-repos on this host; or run claude there once and answer Yes"
  else
    never="start never records trust there (it is the home folder, outside $HOME and $RUNS, or holds remote-session's records or a protected folder)"
    local hit=0; protected_hit "$MAIN" start >/dev/null || hit=$?
    # an answer given in the home folder isn't kept; -ef also knows it in another letter case
    if [ "$hit" != 1 ] || [ "$MAIN" = "$(canon "$HOME")" ] || [ "$MAIN" -ef "$HOME" ]; then
      TRUST_ADVICE="$never; start from a clone in a folder below $HOME or $RUNS"
    else
      TRUST_ADVICE="$never; run claude there once and answer Yes, or start from a clone in a folder below $HOME or $RUNS"
    fi
  fi
  echo "remote-session: $MAIN has no folder trust, and this start runs in a worktree of it, so Claude Code may stop to ask. $TRUST_ADVICE" >&2
  TRUST_ADVICE=": $MAIN has no folder trust. $TRUST_ADVICE"
}
# pf_fix onboarding|trust: the fix preflight adds to that FAIL line; it reads preflight's tr, own and home. --home changes
# only HOME, so for another home a plain claude would write the caller's own config
# shellcheck disable=SC2154 # home and tr are set by preflight, in host-3-commands.sh
pf_fix() {
  local how="as this account" then=" and finish the first-run screens"
  [ -n "$own" ] || how="with HOME set to $home (as its owner, if that is another account)"
  [ "$1" != trust ] || then=", answer Yes to trusting it, then type /exit"
  echo "; fix: $how, run \`claude\` once in $tr in a plain terminal (make the folder if it is missing)$then"
}
# pf_login_expiry: read auth-status JSON on stdin; only an aware ISO timestamp produces a UTC date.
pf_login_expiry() {
  python3 -I -c '
import datetime as dt, json, re, sys
try:
    raw = json.load(sys.stdin).get("loginExpiresAt")
    if not isinstance(raw, str): sys.exit()
    stamp = re.sub(r"\.(\d+)(?=[+-])", lambda m: "." + (m[1] + "000000")[:6], raw.replace("Z", "+00:00"))
    end = dt.datetime.fromisoformat(stamp)
    if end.tzinfo is None: sys.exit()
    end = end.astimezone(dt.timezone.utc)
    seconds = (end - dt.datetime.now(dt.timezone.utc)).total_seconds()
    print("ended" if seconds <= 0 else "soon" if seconds <= 7 * 86400 else "ends",
          end.strftime("%Y-%m-%d"))
except (ValueError, TypeError, AttributeError, OverflowError):
    pass
' 2>/dev/null
}
# pf_claude_login <auth status>: add a known expiry date; warnings keep the existing login result.
pf_claude_login() {
  local as=$1 method expiry="" when day
  case $as in
    *'"loggedIn": true'*)
      method=$(printf %s "$as" | sed -n 's/.*"authMethod": *"\([^"]*\)".*/\1/p')
      command -v python3 >/dev/null 2>&1 && expiry=$(printf %s "$as" | pf_login_expiry)
      read -r when day <<<"$expiry"
      case $when in
        soon) echo "  warn  logged in, $method; ends $day; run \`claude auth login\` as this account" ;;
        ended) echo "  warn  logged in, $method; login ended $day; run \`claude auth login\` as this account" ;;
        ends) ok "logged in, $method; ends $day" ;;
        *) ok "logged in, $method" ;;
      esac ;;
    *) no "not logged in: run \`claude auth login\` as this account" ;;
  esac
}
# pf_codex_probe <command>: bound probes where timeout exists, with the selected home and no inherited Codex home.
pf_codex_probe() {
  if [ -n "$home_given" ]; then bounded 30 env -u CODEX_HOME HOME="$home" bash -lc "$1" 2>&1
  else bounded 30 env HOME="$home" bash -lc "$1" 2>&1; fi
}
# pf_codex: the provider's status text may contain private account details. Use only its exit code.
pf_codex() {
  local cb v
  cb=$(bash -lc 'command -v codex' 2>/dev/null) || cb=""
  if [ -z "$cb" ]; then no "codex not on a login shell's PATH"; return; fi
  if v=$(pf_codex_probe "$(printf %q "$cb") --version"); then
    v=$(grep -m1 -oE '^codex-cli [0-9]+\.[0-9]+\.[0-9]+' <<<"$v") || v=""
    [ -n "$v" ] && ok "$v" || no "codex version unreadable"
  else no "codex version unavailable"; fi
  if pf_codex_probe "$(printf %q "$cb") login status" >/dev/null 2>&1; then ok "codex signed in"
  else no "codex not signed in: run \`codex login\` as this account"; fi
}
# CLAUDE_MIN: the oldest Claude Code supported on a host; stop's interrupt handling was written against it
CLAUDE_MIN=2.1.296
# pf_version <what `claude --version` printed>: preflight's row for it; below CLAUDE_MIN fails, an unreadable one doesn't
pf_version() {
  local v a b c x y z
  v=$(grep -m1 -oE '^[0-9]+\.[0-9]+\.[0-9]+' <<<"$1") || { echo "  ?     claude: version unknown, so $CLAUDE_MIN or later was not checked (--version said: $(head -c 120 <<<"$1" | tr '\n' ' '))"; return 0; }
  IFS=. read -r a b c <<<"$v"; IFS=. read -r x y z <<<"$CLAUDE_MIN"
  if (( 10#$a > x || (10#$a == x && (10#$b > y || (10#$b == y && 10#$c >= z))) )); then ok "claude $(grep -m1 "^$v" <<<"$1")"
  else no "claude $v is older than $CLAUDE_MIN, the oldest supported: run \`claude update\` as this account"; fi
}
# limit_wait: of a pane on stdin, Claude's wait at a usage limit, drawn below the prompt box where the footer is ("Usage
# limit reached · limit resets 3:45pm", "Continuing automatically at 3:45pm · esc to cancel"). Its "esc to cancel" is no
# dialog's: dialog_open and at_prompt ask this, or approve presses Enter on a draft that says "1. Yes". The box is the
# last two borders with the prompt mark first between them, so a dialog's borders don't count, and a numbered option
# below them is a prompt that quotes the words
# debt: the documented wording (code.claude.com/docs/en/interactive-mode), no real capture; upgrade: a hook for a limit stop
limit_wait() {
  LC_ALL=C awk '/^────────/ { b[++n] = NR } { l[NR] = $0 }
    END { if (n < 2 || l[b[n-1] + 1] !~ /^([ \t]|\302\240)*(>|❯|!)/) exit 1
          for (i = b[n] + 1; i <= NR; i++) {
            if (l[i] ~ /^[ \t]*(❯)?[ \t]*[0-9]+\./) exit 1
            s = tolower(l[i])
            if (s ~ /usage limit reached · limit resets|continuing automatically at|continuing shortly|your usage limit has reset/ &&
                s !~ /wrapping up|continuing on|usage credits|lower-priority|lower priority/) w = 1 }
          exit !w }'
}
# limit_shown: the wait below the prompt box (limit_wait), or the last line above it is Claude's notice that a usage limit stopped it ("Usage limit
# reached · limit resets 5pm", "Claude usage limit reached. Your limit will reset at 5pm", "5-hour limit reached ·
# resets 3pm", "You've hit your limit · resets 3pm"). A turn cut off by a limit fires no Stop hook and draws no done
# line, so without this the session reads busy until it resets. Claude also names a limit and its reset while it keeps
# working ("You've used 90% of your weekly limit", "Now using usage credits · Your limit resets", "Lower-priority mode
# is back on until your limit resets", "Fable limit reached · continuing on Opus"), so only the stopping wordings count
# debt: a list of Claude's wordings, read from its binary (2.1.296); upgrade: a hook or status field for a limit stop
limit_shown() {
  local p; p=$(pane)
  # before the interrupt hint: a mode line under the wait may still name it, and approve must not get past the wait
  limit_wait <<<"$p" && return 0
  grep -v '^[[:space:]]*$' <<<"$p" | tail -1 | grep -q 'esc to interrupt' && return 1
  awk '/^────────/ { b[++n] = NR } { l[NR] = $0 }
    END { if (n < 2) exit 1
          for (i = b[n-1] - 1; i > 0; i--) {
            if (l[i] ~ /^[[:space:]]*$/ || l[i] ~ /context used[[:space:]]*$/) continue
            s = tolower(l[i])
            if (s ~ /wrapping up|continuing on|usage credits|lower-priority|lower priority/) exit 1
            exit (s ~ /usage limit reached|[0-9]-hour limit reached|weekly limit reached|you[^ ]*ve hit your (((session|weekly|opus|sonnet) |(monthly |individual |org[^ ]*s (monthly )?|channel[^ ]*s (monthly )?)(spend |usage ))?limit|team[^ ]*s shared budget)/) ? 0 : 1 }
          exit 1 }' <<<"$p"
}
