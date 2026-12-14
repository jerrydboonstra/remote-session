codex_gate "$@"
case $cmd in
preflight)
  model=$1 home=${2:-$HOME} cli=${3:-claude} home_given=${4:-} bad=0
  ok() { echo "  ok    $*"; }
  no() { echo "  FAIL  $*"; bad=1; }
  command -v tmux >/dev/null && ok "tmux $(tmux -V | cut -d' ' -f2)" || no "tmux missing"
  # python3 and the standard tools start and preflight call with no fallback: named here, one line each, not left to a later error
  # (timeout is guarded where it is used; realpath, sha256sum and readlink fall back)
  command -v python3 >/dev/null 2>&1 && ok "python3" || no "python3 missing (the trust check and --settings need it)"
  for c in awk sed grep tr cut head tail wc date seq sleep paste cat mkdir mktemp chmod mv rm env ps dirname basename; do command -v "$c" >/dev/null 2>&1 || no "$c missing (a standard tool remote-session calls)"; done
  lsh() { env HOME="$home" bash -lc "$1" 2>&1; }
  if [ "$cli" = codex ]; then pf_codex; [ "$bad" = 0 ] || exit 5; exit 0; fi
  # another account keeps <home>/runs; only this one's runs file is read, even through a home alias
  own=""; [ "$(canon "$home")" != "$(canon "$HOME")" ] || { own=1; runs_folder; }
  # the binary this account's login shell runs; --home changes only config and token
  cb=$(bash -lc 'command -v claude' 2>/dev/null) || cb=""
  if [ -n "$cb" ]; then v=$(lsh "$(printf %q "$cb") --version") || v="exit $?"; pf_version "$v"; else no "claude not on a login shell's PATH"; cb=claude; fi
  # ask claude itself, not one env var: an interactive `claude auth login` and a
  # CLAUDE_CODE_OAUTH_TOKEN both pass here
  as=$(lsh "$(printf %q "$cb") auth status")
  pf_claude_login "$as"
  # the folder starts run in: $RUNS for this account, <home>/runs for another; trust on it or any folder above it counts
  tr=$home/runs; [ -n "$own" ] && tr=$RUNS
  j=skip; command -v python3 >/dev/null 2>&1 && j=$(python3 -I - "$home" "$tr" <<'PY' 2>&1
import json, os, sys
h, r = sys.argv[1], sys.argv[2]
try: d = json.load(open(os.path.join(h, ".claude.json")))
except Exception as e: print("unreadable", e); sys.exit()
p = d.get("projects", {})
up = [r]
while os.path.dirname(up[-1]) != up[-1]: up.append(os.path.dirname(up[-1]))
print("onboarded" if d.get("hasCompletedOnboarding") else "not-onboarded",
      "trusted" if any(p.get(k, {}).get("hasTrustDialogAccepted") for k in up) else "untrusted")
PY
)
  case $j in skip) ;;
    *unreadable*) no "~/.claude.json: $j" ;;
    *) [[ $j == onboarded* ]] && ok "onboarding done" || no "onboarding not done: the TUI will stop at the login-method screen$(pf_fix onboarding)"
       [[ $j == *" trusted" ]] && ok "folder trust accepted for $tr" || no "no folder trust for $tr: every start stops at a trust prompt$(pf_fix trust)" ;;
  esac
  # the one named, else Haiku: every preflight makes one small paid call, so with nothing named it takes the cheapest
  # model, not claude's own default (which start still uses)
  model=${model:-haiku}
  # bounded where the login shell has timeout (a stock Mac has none). Under HOME: claude reads CLAUDE.md upward, /tmp included
  pd=$(mktemp -d "$HOME/.rs-p.XXXXXX") || { no "model $model: no private folder"; exit 5; }; trap 'rm -rf "$pd"' EXIT
  r=$(lsh "cd $(printf %q "$pd") || exit; tmo=''; command -v timeout >/dev/null 2>&1 && tmo='timeout 120'; DISABLE_AUTOUPDATER=1 \$tmo $(printf %q "$cb") -p --model $(printf %q "$model") --setting-sources user --strict-mcp-config 'Reply with the single word OK' </dev/null")
  if grep -qw OK <<<"$r"; then ok "model $model answers"; else no "model $model: $(head -c 300 <<<"$r" | tr '\n' ' ')"; fi
  [ "$bad" = 0 ] || exit 5; exit 0 ;;
start)
  # --tmux-name N: the session is N itself, with no rs- prefix, and N is its name for every later command; a marker file
  # tells sess so. $1 becomes N here, so the records below (events, settings) are N's too
  # oname: the <name> the caller gave, which workspace printed the folder for; --tmux-name replaces $1 just below
  oname=$1 tn=${11:-} sname=${12:-} ws=${13:-}
  [ -z "$tn" ] || { slug "$1"; set -- "$tn" "${@:2}"; }
  runs_folder
  sess "$1"; S=rs-$1; [ -z "$tn" ] || S=$tn; [ -f "$CF" ] && fail "$1 names a cloud session ($(cloud_url)); stop it first"; dir=$2 model=$3 mode=$4 prompt=${5:-} rc=${6:-off} rcname=${7:-} allow=${8:-} advisor=${9:-} resume=${10:-} agent=${14:-} csettings=${15:-} plugin=${16:-off} callhost=${17:-} callroot=${18:-} udirs=${19:-} secrets=${20:-} swait=${21:-180} cli=${22:-claude} effort=${23:-} adirs=${24:-} network=${25:-} no_tools=${26:-}
  [ "$cli" = codex ] || paste_safe "$prompt" "the prompt"
  CODEX_NAME=$1 CODEX_CREATED=""
  rm -f "$STATE/$1.startfail" "$STATE/$1.codex-exit"
  # the caller checked it (10 to 900); an older caller sends none, and a hand-built body is held to the same range
  [[ $swait =~ ^[1-9][0-9]{1,2}$ ]] && [ "$swait" -ge 10 ] && [ "$swait" -le 900 ] || swait=180
  # the merge below needs python3 on this host; found before anything is made
  [ -z "$csettings" ] || command -v python3 >/dev/null 2>&1 || fail "--settings needs python3 on this host to merge the caller's settings; nothing was started"
  if [ -n "$ws" ]; then
    # --workspace provider-worktree: $dir is <main>, a URL or a base clone's path, never a run folder; a URL must not reach $RUNS
    base_for "$dir" || fail "no single base clone for $dir: list its checkout in $RCF/bases (one absolute path per line), or give the checkout's own path; nothing was started"
    d=$BASE/.claude/worktrees/$oname
  else
    case $dir in /*) d=$dir ;; *) d=$RUNS/$dir ;; esac
    [ "$cli" = codex ] || d=$(canon "$d")
  fi
  if [ "$cli" = codex ]; then codex_start_dir; else start_dir_ok "$d"; fi
  tm has-session -t "=$S" 2>/dev/null && fail "$S is already running; stop it first"
  [ -z "$tn" ] || ! tm has-session -t "=rs-$tn" 2>/dev/null || fail "rs-$tn is already running; $tn would share its records, so stop it first"
  # the other way round: a start without --tmux-name must not take over the records of a running --tmux-name session of that name
  [ -n "$tn" ] || ! plain_ours "$1" || fail "$1 is already running as a --tmux-name session; stop it first"
  no_other "$1"
  if [ "$cli" = codex ]; then codex_check "$1"; else
  check_plugin_dirs; check_secrets
  # the session's settings are built here, after every refusal above and before anything is made, so a failed merge leaves nothing behind
  install_hooks
  # --allow rules go in this session's own copy of the settings, as permissions.allow; each rule was
  # checked locally to hold none of " \ # &, so it drops into the JSON and the sed below as it stands
  settings=$STATE/hooks.json; rm -f "$STATE/$1.settings.json"   # one per name, never a stale one
  if [ -n "$csettings" ]; then
    # the caller's settings (checked to be one JSON object on the calling side) merged into the session's settings file:
    # remote-session's hooks stay (the caller's disableAllHooks is ignored), the caller's entries for a shared event come after them, permissions merge key by key
    # (allow combined with --allow's rules), and any other key takes the caller's value. A failed merge never falls back to
    # the shared hooks file: the session would run without what the caller asked for.
    settings=$STATE/$1.settings.json
    # env values: python3 gets an owner-only file's path, never the text; the trap removes it
    ( umask 077; cs=$(mktemp "$STATE/.caller-settings.XXXXXX") && trap 'rm -f "$cs"' EXIT && printf '%s' "$csettings" > "$cs" &&
      python3 -I - "$STATE/hooks.json" "$settings" "$cs" "$allow" <<'PY'
import json, os, sys
base = json.load(open(sys.argv[1]))
with open(sys.argv[3]) as f:
    caller = json.load(f)
rules = [r for r in sys.argv[4].split("\n") if r]
for k, v in caller.items():
    if k == "disableAllHooks":
        continue   # remote-session's hooks must load: idle, send and wait read them
    if k == "hooks":
        hooks = base.setdefault("hooks", {})
        for ev, entries in v.items():
            hooks[ev] = hooks.get(ev, []) + (entries if isinstance(entries, list) else [entries])
    elif k == "permissions":
        base.setdefault("permissions", {}).update(v)
    else:
        base[k] = v
if rules:
    perm = base.setdefault("permissions", {})
    allow = list(perm.get("allow", []))
    for r in rules:
        if r not in allow:
            allow.append(r)
    perm["allow"] = allow
# the file may hold the caller's env values: owner-only
with os.fdopen(os.open(sys.argv[2], os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
    json.dump(base, f)
PY
    ) || { rm -f "$settings"; fail "couldn't merge --settings into the session's settings file; nothing was started"; }
  elif [ -n "$allow" ]; then
    list=$(printf '%s\n' "$allow" | sed 's/.*/"&"/' | paste -sd, -)
    settings=$STATE/$1.settings.json
    sed "s#}\$#,\"permissions\":{\"allow\":[$list]}}#" "$STATE/hooks.json" > "$settings"
  fi
  fi   # Claude-only settings
  if [ -n "$ws" ]; then
    # a folder already there is reused only when it is a worktree of this base; any other is left as it is. Every refusal above ran first
    if [ -e "$d" ]; then
      wl=$(git -C "$BASE" worktree list --porcelain 2>/dev/null); grep -qxF "worktree $d" <<<"$wl" || fail "$d exists and is not a worktree of $BASE; left as it is, nothing was started"
    else
      git -C "$BASE" check-ignore -q ".claude/worktrees/$oname/x" 2>/dev/null || echo "remote-session: .claude/worktrees/ is not ignored in $BASE; add it to the repo's .gitignore" >&2
      ref=HEAD
      if [ -n "$BREMOTE" ]; then
        git -C "$BASE" fetch --quiet "$BREMOTE" >/dev/null 2>&1 || echo "remote-session: fetch of $BREMOTE in $BASE failed; the worktree starts from what the base has" >&2
        ref=$(git -C "$BASE" symbolic-ref -q "refs/remotes/$BREMOTE/HEAD") || ref=HEAD
      fi
      git -C "$BASE" worktree prune >/dev/null 2>&1 || true   # a folder deleted by hand leaves a registration that would refuse the add
      wt_out=$(git -C "$BASE" worktree add --detach "$d" "$ref" 2>&1) || fail "couldn't make the worktree $d: $(tail -2 <<<"$wt_out" | tr '\n' ' ')"
    fi
    mkdir -p "$STATE"; printf '%s\t%s\n' "$d" "$BASE" > "$STATE/$1.workspace"
  fi
  mkdir -p "$d"
  [ "$cli" = codex ] || trust "$d"
  # --with-plugin (deprecated alias), after the last refusal above and the worktree, as close to the tmux start as it goes: a refused start leaves no file.
  # The id comes only from this host's with-plugin file, one <name>@<marketplace> line; a bad file or a settings file that isn't a JSON object warns and changes nothing.
  # The id, the folder and the file go to python3 as arguments, never into its text.
  if [ "$plugin" = on ]; then
    echo "remote-session: --with-plugin is deprecated and goes in a later release; name the plugin in the folder's .claude/settings.local.json instead" >&2
    wp_id="" wp_n=0
    if [ -f "$RCF/with-plugin" ]; then
      wp_n=$(grep -c '' "$RCF/with-plugin" 2>/dev/null) || wp_n=0
      [ "$wp_n" = 1 ] && wp_id=$(head -n 1 "$RCF/with-plugin" 2>/dev/null) || wp_id=""
      [[ $wp_id =~ ^[A-Za-z0-9._-]+@[A-Za-z0-9._-]+$ ]] || { echo "remote-session: $RCF/with-plugin is not one <name>@<marketplace> line; starting without a plugin" >&2; wp_id=""; }
    else
      echo "remote-session: no plugin named in ~/.config/remote-session/with-plugin; starting without one" >&2
    fi
    if [ -n "$wp_id" ]; then
      command -v python3 >/dev/null 2>&1 || echo "remote-session: --with-plugin needs python3 on this host to merge the plugin; starting without one" >&2
      command -v python3 >/dev/null 2>&1 && python3 -I - "$wp_id" "$d/.claude" "$d/.claude/settings.local.json" <<'PY' || echo "remote-session: couldn't merge the plugin into $d/.claude/settings.local.json (left as it was); starting without one" >&2
import json, os, sys, tempfile
pid, folder, path = sys.argv[1:4]
data = {}
if os.path.exists(path):
    data = json.load(open(path))   # a file that isn't JSON raises: nothing is written
    if not isinstance(data, dict):
        raise SystemExit(1)
ep = data.get("enabledPlugins", {})
if not isinstance(ep, dict):
    raise SystemExit(1)
if ep.get(pid) is True:
    raise SystemExit(0)
ep[pid] = True
data["enabledPlugins"] = ep
os.makedirs(folder, exist_ok=True)
fd, tmp = tempfile.mkstemp(dir=folder, prefix=".settings.local.")
with os.fdopen(fd, "w") as f:
    json.dump(data, f, indent=2); f.write("\n")
os.replace(tmp, path)
PY
    fi
  fi
  # cd first: a pane of a tmux server whose own folder was deleted can come up there despite -c; a start folder that's
  # gone by now (removed after mkdir) prints a line the wait below turns into a refusal
  # new_pane: the session's pane, a scrubbed login shell in the start folder, and a --tmux-name session's marker; a restart
  # that had to kill the session makes it again
  new_pane() {
    # MADE only once new-session has made it, on each call (a restart's too): one of that name another start made is not ours to stop
    MADE=""
    if [ "$cli" = codex ]; then codex_create "$1"
    else
    tm new-session -d -s "$S" -x 200 -y 50 -c "$d" "$(cd_or_gone "$d")${scrub}exec bash -l" </dev/null >/dev/null 2>&1 ||
      fail "couldn't make the tmux session $S (another start may have just made one of that name); this start made nothing"
    MADE=$S   # from here on, a failed start stops this session (start_left)
    fi
    sleep 0.5
    if [ -n "$tn" ] && [ "$cli" = codex ]; then
      local server id created
      IFS=/ read -r server id created <<<"$CODEX_CREATED"
      printf '%s %s\n' "$id" "$created" > "$STATE/$1.plain" || fail "couldn't write the id of $S"
    elif [ -n "$tn" ]; then tm display-message -p -t "=$S:" '#{session_id} #{session_created}' > "$STATE/$1.plain" || fail "couldn't read the id of $S"; else rm -f "$STATE/$1.plain"; fi   # one name, one kind: a later rs-<name> start must not read N's marker
  }
  mkdir -p "$STATE" || fail "couldn't make the session state folder $STATE"
  new_pane "$1"
  ev_file "$1"; : > "$EV" || fail "couldn't create the session events file $EV"
  rm -f "$STATE/$1.draft"   # a session that ended without stop leaves its first-seen record; the submit count restarts at 0 here, so a stale record could match again
  if [ "$cli" = codex ]; then codex_start "$1"; exit 0; fi
  # Remote Control is off unless the caller passed --remote-control (see the local start): it needs a full
  # claude.ai login; under token auth (CLAUDE_CODE_OAUTH_TOKEN) the banner prints "/rc failed".
  rcflag=""
  [ "$rc" = on ] && rcflag=" --remote-control $(printf %q "$rcname")"
  # the record of the last Remote Control switch (rc_record_set): a start with --remote-control says on, a plain start clears it
  if [ "$rc" = on ]; then rc_record_set on; else rm -f "$RCREC"; fi
  # no model named: no --model, so the session runs on the default a session started by hand here would
  mflag=""; [ -z "$model" ] || mflag=" --model $(printf %q "$model")"
  # --advisor: claude's server-side advisor tool on that model, for this session only; none named, none passed
  [ -z "$advisor" ] || mflag+=" --advisor $(printf %q "$advisor")"
  # --resume: an earlier conversation, under the same start-up as any other session
  [ -z "$resume" ] || mflag+=" --resume $(printf %q "$resume")"
  # --session-name: claude's -n, the conversation name its own -r resumes by
  [ -z "$sname" ] || mflag+=" -n $(printf %q "$sname")"
  # --agent: claude's --agent, which runs the session as that agent
  [ -z "$agent" ] || mflag+=" --agent $(printf %q "$agent")"
  # the host's claude version, read before the launch: it decides the status mod, and the live.sh warning below names it.
  # bounded where timeout exists, and the first line that holds a version, in case a profile prints a banner first
  cv=$(bounded 20 bash -lc 'claude --version' 2>/dev/null </dev/null | grep -m1 -E '[0-9]+\.[0-9]+\.[0-9]+') || cv=""
  stf=$STATE/$1.status mod="" dropped="" why=""
  ! mod_on "$cv" || { install_mod "$STATE/mod" && mod=1; }
  launch_flags "$mod"
  # launch_wait: type the claude command line into the pane's shell, and wait up to swait seconds (REMOTE_SESSION_START_WAIT) for
  # claude's prompt and its SessionStart. The wait holds only while claude is alive: once its process has been seen, its going
  # fails the start at once. Each call (a restart after a refused --plugin-dir or an update) gets the whole wait again
  launch_wait() {
    local t0 seen="" gone=0 now
    rm -f "$stf" "$stf.tmp"   # never an earlier claude's status file
    tm send-keys -t "=$S:" -l "$launch"
    tm send-keys -t "=$S:" Enter
    t0=$(date +%s)
    while :; do
      sleep 0.5; p=$(pane)
      grep -qiE 'trust the files|Yes, I trust' <<<"$p" && { tm kill-session -t "=$S"; fail "stopped at a folder-trust prompt (run preflight)"; }
      grep -qiE 'Select login method|Choose the text style' <<<"$p" && { tm kill-session -t "=$S"; fail "stopped at onboarding (run preflight)"; }
      grep -qF "$GONE" <<<"$p" && { tm kill-session -t "=$S"; fail "the start folder $d is gone; nothing was started"; }
      # only below the line that started claude: a login shell that complained and then cd'd into the start folder
      # (bash prints getcwd under a deleted server folder) left its complaint above it
      sed -n '/RS_EVENTS=/,$p' <<<"$p" | grep -qiE 'current working directory was deleted|getcwd: cannot access' &&
        { tm kill-session -t "=$S"; fail "the session's shell came up in a deleted folder, not $d; nothing was started"; }
      # claude refuses an advisor it can't pair with the model ("... cannot be used as an advisor", "... cannot advise ...")
      if [ -n "$advisor" ] && l=$(grep -iE 'cannot be used as an advisor|cannot advise|does not support the advisor' <<<"$p" | head -1); then
        tm kill-session -t "=$S"; fail "claude refused --advisor $advisor: $(sed 's/^[[:space:]]*//' <<<"$l"); stopped it"
      fi
      # a claude older than 2.1.174 has no --advisor: it exits at once with "error: unknown option '--advisor'"
      if [ -n "$advisor" ] && grep -qF "unknown option '--advisor'" <<<"$p"; then
        tm kill-session -t "=$S"; fail "--advisor needs Claude Code 2.1.174 or later, and this host's claude ($(bash -lc 'claude --version' 2>/dev/null | head -1)) doesn't take it; stopped it"
      fi
      # an older claude, or managed settings, can refuse --plugin-dir, and claude exits: one restart without any, each dropped
      # path named. Only with claude gone: a resumed conversation can show the same words, and the launch line would be typed
      # into its prompt
      if [ -n "$mod$udirs" ] && why=$(plugin_refusal) && ! claude_alive; then
        [ -z "$mod" ] || say "plugin-dir: $STATE/mod dropped: $why"
        dropped=$udirs dwhy=${why% (disableSideloadFlags)}
        mod="" udirs=""; launch_flags ""; tm send-keys -t "=$S:" -R; tm clear-history -t "=$S:"; launch_wait; return
      fi
      tackroom_died "$p"
      [ "$(last_event)" = SessionStart ] && grep -qE '^❯' <<<"$p" && break
      now=$(date +%s)
      # claude seen, then gone on two polls in a row: it exited during the wait. The second poll's fresh pane goes through every
      # refusal above first, so a claude that printed its refusal and exited after this poll's capture still gets its own message
      if claude_alive; then seen=1 gone=0
      elif [ -n "$seen" ]; then
        gone=$((gone + 1))
        [ "$gone" -lt 2 ] || { tm kill-session -t "=$S"; fail "claude exited $((now - t0))s into the ${swait}s wait for its prompt: $(tail -5 <<<"$p" | tr '\n' ' ')"; }
      fi
      [ $((now - t0)) -ge "$swait" ] && { tm kill-session -t "=$S"; fail "claude didn't reach its prompt in ${swait}s: $(start_missing "$p"); $(tail -5 <<<"$p" | tr '\n' ' ')"; }
    done
  }
  launch_wait
  # Claude Code installed an update since its last start: restart once, before anything is said, so the session runs the
  # installed version. /exit first, so claude ends cleanly and logs its SessionEnd; the session is killed and made again
  # only if claude is still running 10 s later. The same command line runs again, flags and records unchanged.
  if update_shown; then
    exit_claude   # as stop does
    now=$(date +%s); end=$(( now + 10 ))
    while [ "$(date +%s)" -lt "$end" ]; do sleep 0.25; [ "$(last_event)" = SessionEnd ] && ! claude_alive && break; done
    # a failed kill leaves the session this start made running: fail with MADE still naming it, so the line says so
    if claude_alive; then tm kill-session -t "=$S" || fail "couldn't stop $S to restart it after the update"; new_pane "$1"
    # the shell's screen still shows the old claude, notice included: clear it (update_shown reads only below the last
    # launch line in any case)
    else tm send-keys -t "=$S:" -R; tm clear-history -t "=$S:"; fi
    : > "$EV"; rm -f "$STATE/$1.draft"   # the count restarts at 0, so the old first-seen record goes with it
    say "restarted $1: Claude Code had installed an update"
    launch_wait
    ! update_shown || say "  warning: still shows the update notice after one restart"
  fi
  ml=$(modeline)
  case $mode in auto) want="auto mode on" ;; bypassPermissions) want="bypass permissions on" ;;
    acceptEdits) want="accept edits on" ;; plan) want="plan mode on" ;; default) want="manual mode on" ;; *) want="" ;; esac
  # a session wrongly stopped mid-turn costs more than one in the wrong mode, so only a status line that was found, shows another
  # mode, and belongs to a session that has started no turn stops it; anything less warns and leaves it running
  if [ -n "$want" ]; then
    if [ -z "$ml" ]; then
      say "  warning: no status line on the screen, so --mode $mode wasn't checked; the session is left running (read it with: remote-session screen $1)"
    elif [[ $ml != *"$want"* ]]; then
      if turn_started; then
        say "  warning: asked for --mode $mode, but the status line shows '$ml'; the session has started a turn, so it is left running (check its mode with: remote-session screen $1)"
      else
        tm kill-session -t "=$S"; fail "asked for --mode $mode, but the session shows '$ml' (this model or account doesn't offer that mode); stopped it"
      fi
    fi
  fi
  say "started $1 in $d (${model:-default model}${advisor:+, advisor $advisor}, ${ml:-mode not read})"
  [ -z "$udirs" ] || while IFS= read -r pd; do say "  plugin-dir: $pd"; done <<<"$udirs"
  [ -z "$dropped" ] || while IFS= read -r pd; do say "  plugin-dir dropped: $pd ($dwhy)"; done <<<"$dropped"
  if [ "$rc" = on ]; then
    # report what the banner says rather than assume; a failure here does not fail the start
    rcline=$(pane | grep -iE 'remote control|/rc ' | head -1 | sed 's/^[[:space:]]*//')
    say "  remote control: ${rcline:-requested as $rcname (no banner line; check with screen)}"
  fi
  # Claude Code's screens and timings are what every check here reads, and they change between versions. tests/live.sh
  # records the version it passed on; a version it hasn't passed on gets one warning, and the start stands (it warns, never refuses)
  if [ -n "$cv" ] && [ "$(cat "$STATE/live-passed-version" 2>/dev/null)" != "$cv" ]; then
    # live.sh is in the caller's plugin folder, not on the host, so the command names the host as the caller does
    say "  warning: started anyway; tests/live.sh hasn't passed on this host's version, $cv"
    say "  to check it (tests/live.sh makes paid calls), from the remote-session plugin folder on the calling machine ($callroot), run: REMOTE_SESSION_HOST=$(printf %q "$callhost") bash tests/live.sh"
  fi
  if [ -n "$prompt" ]; then QUEUED=""; paste_prompt "$prompt" retry; say "sent the prompt"; fi ;;
cloud)
  sess "$1"; dir=$2 prompt=$3 clone=$4 github=$5 label=${6:-$1} never=${7:-} model=${8:-}
  # always named by the caller: a cloud session must never run on the account's default model
  [ -n "$model" ] || fail "cloud needs a model (--model); there is no default"
  runs_folder
  case $dir in /*) d=$dir ;; *) d=$RUNS/$dir ;; esac
  d=$(canon "$d")
  [[ $d == "$RUNS"/* ]] || fail "$d is outside $RUNS"
  [ -f "$CF" ] && fail "$1 already names a cloud session ($(cloud_url)); stop it first"
  tm has-session -t "=$S" 2>/dev/null && fail "$1 is already running; stop it first"
  no_other "$1"
  # repos named in the caller's never-github list must not reach GitHub; refuse them wherever they could
  # come in: by text in the clone URL, the origin or --github, and by content (a listed root commit)
  # a text line, like a root line below, is read past an inline # comment and the spaces (a CR included) around it, so
  # "project-a # the private repo" refuses project-a rather than standing as a pattern nothing matches
  nogh() { local w; shopt -s nocasematch; while IFS= read -r w; do w=${w%%#*}; w=${w#"${w%%[![:space:]]*}"}; w=${w%"${w##*[![:space:]]}"}
    [ -n "$w" ] && [[ $1 == *"$w"* ]] && fail "$1 matches '$w' in never-github, which never goes to GitHub"; done <<<"$never"; shopt -u nocasematch; }
  # a root line is a full sha, read past spaces, a CR and an inline # comment so a stray one can't void it.
  # A shallow checkout's roots are its shallow boundary, not the repo's, so with any root listed it is
  # refused outright; every local ref counts, not only HEAD
  roots=$(sed 's/#.*//; s/[[:space:]]//g' <<<"$never" | tr A-F a-f | grep -xE '[0-9a-f]{40}' || true)
  noroot() {
    local r; [ -n "$roots" ] || return 0
    [ "$(git -C "$d" rev-parse --is-shallow-repository)" = false ] || fail "$d is a shallow checkout, so its root commit can't be checked against never-github; use a full clone"
    for r in $(git -C "$d" rev-list --max-parents=0 --all); do grep -qxF "$r" <<<"$roots" && fail "$d has root commit $r, which never-github lists: that repo never goes to GitHub"; done; return 0; }
  nogh "$clone"; nogh "$github"
  # a folder this call clones is removed again if anything fails before the session starts, so a retry
  # with the same --clone and --github isn't refused as an existing checkout
  cloned=""; trap '[ -z "$cloned" ] || rm -rf -- "$cloned"' EXIT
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
  ref=$(git -C "$d" symbolic-ref -q --short HEAD || git -C "$d" rev-parse HEAD)
  trust "$d"
  mkdir -p "$STATE"; printf '%s' "$prompt" > "$STATE/$1.prompt"; printf '%s' "$label" > "$STATE/$1.label"; printf '%s' "$model" > "$STATE/$1.model"; printf '%s' "$ref" > "$STATE/$1.ref"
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
  echo "${url##*/} $url $d" > "$CF"; cloned=""
  say "started cloud $1: $url" ;;
send)
  sess "$1"; text=$2
  paste_safe "$text" "the message"
  if [ -f "$CF" ]; then
    read -r id url d < "$CF"
    # no tmux needed: -p with --cloud sends the message and returns without waiting for a reply
    tmo=""; command -v timeout >/dev/null 2>&1 && tmo="timeout 120"
    out=$(cd "$d" 2>/dev/null || { p=$(mktemp -d "$HOME/.rs-p.XXXXXX") && trap 'rm -rf "$p"' EXIT && cd "$p"; } || exit; DISABLE_AUTOUPDATER=1 $tmo claude -p "$text" --cloud "$id" </dev/null 2>&1) \
      && grep -q 'Sent to cloud session' <<<"$out" || fail "cloud send failed: $(tail -3 <<<"$out" | tr '\n' ' ')"
    say "sent (cloud; no reply comes back here: read results from git or $url)"; exit 0
  fi
  send_into "$1" "$text"
  if [ -n "$QUEUED" ]; then say "queued (it was busy)"
  elif [ -n "$COMMAND" ]; then say "sent (a slash command; it fires no prompt event, so read the result with screen)"
  else say "sent"; fi ;;
idle)
  # idle <name> [why]: with why, a second line names the source of the word and what the status file was
  sess "$1"; no_cloud "$1" watch; w=$(state_why); st=${w%% *}
  # typed: idle, but the prompt box holds text this launcher didn't send (the owner's draft), so a paste would join it. An
  # earlier send's own text, left by a lost Enter, is not a draft: the next send clears it
  if [ "$st" = idle ] && [ -n "$(draft_text)" ]; then
    pend=$STATE/${S#rs-}.pending
    [ -f "$pend" ] && { box=$(draft_text | tr -d '[:space:]'); [ "$box" = "$(tr -d '[:space:]' < "$pend")" ] || [[ $box == "[Pastedtext"* ]]; } || st=typed
    # a draft typed in an idle session: note when it was first seen, for clear
    [ "$st" != typed ] || draft_seen "$(draft_hash)" >/dev/null
  fi
  # anything but a draft in an idle box ends the note: a draft that was submitted must not hand its age to the next one
  # the owner types (busy included: the turn that took the draft has begun)
  [ "$st" = typed ] || draft_gone
  echo "$st"; [ "${2:-}" != why ] || { w=${w#* }; echo "source: ${w%% *}, ${w#* }"; }
  exit "$(code "$st")" ;;
clear)
  # clear <name> <seconds> [save]: empties a stale draft, never waiting: a draft first seen less than <seconds> ago (or changed since
  # it was first seen) stays, and the caller asks again on its next ring. Never prints the draft, bar save's line below. This reverses "any other text
  # in the box is the owner's draft" for this verb only: send and reload still refuse over a draft. With the word save, the one
  # place the draft leaves the host: a marked line, "rs-draft: <base64>", which the caller takes out before it prints anything
  sess "$1"; no_cloud "$1" clear; older=$2 save=${3:-}
  # no events file: nothing can show a submit since a draft was first seen, so a session that has none is never cleared,
  # however old its draft looks (state would call it busy). A session that is not up is still reported missing
  if [ ! -f "$EV" ] && tm has-session -t "=$S" 2>/dev/null; then say "no submit record; left"; exit 6; fi
  st=$(state)
  case $st in busy|permission|exited|missing|limit) draft_gone; echo "$st"; exit "$(code "$st")" ;; esac
  if [ "$st" = dialog ] || dialog_open; then draft_gone; echo dialog; exit 9; fi
  [ -z "$save" ] || save_top
  draft=$(draft_text)
  if [ -z "$draft" ]; then draft_gone; say "nothing to clear"; exit 0; fi
  # the text an earlier send left behind (its Enter was lost) is not a draft, as idle reads it: the next send clears it
  pend=$STATE/${S#rs-}.pending
  if [ -f "$pend" ]; then box=$(printf %s "$draft" | tr -d '[:space:]')
    if [ "$box" = "$(tr -d '[:space:]' < "$pend")" ] || [[ $box == "[Pastedtext"* ]]; then say "nothing to clear"; exit 0; fi
  fi
  # the draft is read and hashed once: the age, the count and the Ctrl-C all speak of this text. Before each Ctrl-C the
  # hash and the state are checked again, so text typed since, or a turn begun since, is left alone
  h0=$(printf %s "$draft" | tr -d '[:space:]' | { sha256sum 2>/dev/null || shasum -a 256; } | cut -d' ' -f1)
  first=$(draft_seen "$h0"); age=$(( $(date +%s) - first ))
  [ "$age" -ge "$older" ] || { say "draft too new (${age}s)"; exit 6; }
  [ -z "$save" ] || save_whole "$draft"
  n=$(printf %s "$draft" | utf8_count)
  # encoded before any key is sent: a draft that can't be handed to the caller stays in the box
  b64=""
  [ -z "$save" ] || { b64=$(printf %s "$draft" | base64 | tr -d '\n') && [ -n "$b64" ]; } || fail "$1: couldn't encode the draft to save it; left it in the box"
  # Ctrl-C empties a Claude Code prompt box; it is sent only while the box holds the same text, since a second one on an
  # empty box would count toward quitting
  for i in 1 2; do
    [ -n "$(draft_text)" ] || break
    [ "$(draft_hash)" = "$h0" ] || { draft_seen "$(draft_hash)" >/dev/null; say "draft too new (0s)"; exit 6; }
    st=$(state)
    case $st in busy|permission|exited|missing|limit) echo "$st"; exit "$(code "$st")" ;; esac
    if [ "$st" = dialog ] || dialog_open; then echo dialog; exit 9; fi
    [ -z "$b64" ] || { say "rs-draft: $b64"; b64=""; }   # once, just before the first Ctrl-C
    tm send-keys -t "=$S:" C-c; sleep 0.5
  done
  [ -z "$(draft_text)" ] || fail "$1: the draft is still in the prompt box after Ctrl-C; read it with screen"
  draft_gone; say "cleared $n characters"; exit 0 ;;
rc)
  # rc <name> <on|off> <title>, or rc <name> state
  sess "$1"; no_cloud "$1" "switch"
  if [ "$2" = state ]; then rc_read; exit $?; fi
  rc_switch "$2" "$3" ;;
approve)
  sess "$1"; no_cloud "$1" approve; expect=$2; [ "$(state)" = permission ] || fail "$1 is not at a permission prompt"
  # dlg_read, dlg_asks, squeeze: lib/host-2-screen.sh
  dlg=$(dlg_read)
  on_yes=${dlg%%$'\n'*}; dlg=${dlg#"$on_yes"}; dlg=${dlg#$'\n'}
  # Enter picks the highlighted option, so only when the highlight is on "1. Yes"
  top=${on_yes#* }; on_yes=${on_yes% *}
  [ "$on_yes" = 1 ] || fail "the highlight isn't on '1. Yes'; read it with screen"
  if [ -n "$expect" ]; then
    # with its top scrolled off, a line the command draws could pass for the dialog's own
    [ "$top" = 1 ] || fail "the dialog's top isn't on the screen, so --expect can't check it; read it with screen"
    want=$(squeeze "$expect"); got=$(squeeze "$(dlg_asks "$dlg")")
    [ -n "$want" ] && [ "$want" = "$got" ] || fail "the dialog doesn't ask for exactly '$expect' (pass the whole command, or the line under the title):
$dlg"; fi
  tm send-keys -t "=$S:" Enter
  # the dialog closing is the answer; the tool's own event may come much later. Another dialog may open at once: the same
  # one gone, seen twice. That one logs no event here, which would hide its own permission event
  prev=""
  for i in $(seq 1 40); do sleep 0.25
    at_prompt || { echo "$(date +%s) Approved" >> "$EV"; say "approved:"; sed 's/^/  /' <<<"$dlg"; exit 0; }
    now=$(dlg_read); case $now in *$'\n'*) now=${now#*$'\n'} ;; *) now="" ;; esac
    [ -n "$now" ] && [ "$now" != "$dlg" ] && [ "$now" = "$prev" ] && { say "approved; another dialog is now up: read it with screen"; sed 's/^/  /' <<<"$dlg"; exit 0; }
    prev=$now
  done
  fail "pressed Enter, but the dialog is still up after 10s; check with screen" ;;
deny)
  sess "$1"; no_cloud "$1" answer; [ "$(state)" = permission ] || fail "$1 is not at a permission prompt"
  deny_prompt ;;
screen)
  sess "$1"; no_cloud "$1" read; tm has-session -t "=$S" 2>/dev/null || fail "$1 is missing"
  GHOST=${3:+1} nodim -J -S "-$2" | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' ;;
workspace)
  # workspace <name> <main>: where start --workspace provider-worktree would put <name>'s worktree; makes nothing
  slug "$1"
  base_for "$2" || fail "no single base clone for $2: list its checkout in $RCF/bases (one absolute path per line), or give the checkout's own path"
  say "$BASE/.claude/worktrees/$1"; exit 0 ;;
clean)
  # clean <dir>: remove a worktree start --workspace made. <dir> is named by a $STATE/*.workspace record, or sits under a listed
  # base; a path that is already gone also counts when it has the form <checkout>/.claude/worktrees/<name>
  d=$(canon "$1"); [[ $1 == /* ]] || fail "clean takes an absolute folder: $1"
  base="" recs=()
  for f in "$STATE"/*.workspace; do [ -f "$f" ] || continue
    IFS=$'\t' read -r rp rb < "$f" || true
    [ "$rp" = "$d" ] && { base=$rb; recs+=("$f"); }; done
  if [ -z "$base" ]; then
    while IFS= read -r b; do [ -n "$b" ] || continue
      [[ $d == "$b"/.claude/worktrees/* && ${d#"$b"/.claude/worktrees/} != */* ]] && { base=$b; break; }; done < <(bases_list)
  fi
  if [ ! -e "$d" ]; then
    if [ -z "$base" ]; then
      nm=${d##*/}; pa=${d%/*}; [ "$pa" = "${pa%/.claude/worktrees}/.claude/worktrees" ] && [ -n "$nm" ] && c=${pa%/.claude/worktrees} &&
        git -C "$c" rev-parse --git-dir >/dev/null 2>&1 && base=$c
      [ -n "$base" ] || fail "$d is not a worktree start --workspace made (no record names it, no listed base holds it); left alone"
    fi
    git -C "$base" worktree prune >/dev/null 2>&1 || true
    [ "${#recs[@]}" = 0 ] || rm -f "${recs[@]}"
    say "removed $d: already gone"; exit 0
  fi
  [ -n "$base" ] || fail "$d is not a worktree start --workspace made (no record names it, no listed base holds it); left alone"
  wl=$(git -C "$base" worktree list --porcelain 2>/dev/null); grep -qxF "worktree $d" <<<"$wl" || fail "$d is not a worktree of $base; left alone"
  keep() { say "kept $d: $1"; exit 5; }
  # a record naming this folder whose session is up
  for f in ${recs[@]+"${recs[@]}"}; do n=$(basename "$f" .workspace)
    ( sess "$n"; tm has-session -t "=$S" 2>/dev/null ) && keep "session $n is running in it"; done
  # a process with its working directory in the folder: /proc where it has one, else lsof. RS_CLEAN_NO_PROC=1 skips /proc,
  # so a test can reach the lsof branch on Linux (a seam for tests, not a setting)
  if [ -z "${RS_CLEAN_NO_PROC:-}" ] && [ -r /proc/self/cwd ]; then
    for c in /proc/[0-9]*/cwd; do w=$(readlink "$c" 2>/dev/null) || continue
      [[ $w == "$d" || $w == "$d"/* ]] && { pid=${c#/proc/}; keep "a process is in it (pid ${pid%/cwd})"; }; done
  elif command -v lsof >/dev/null 2>&1; then
    # lsof +D exits 1 even when it lists a holder (macOS), so its status says nothing: read every process's cwd instead
    dp=$(cd "$d" && pwd -P) || keep "can't tell if a process is in it"
    cw=$(lsof -a -d cwd -Fn 2>/dev/null) || true
    grep -q '^n' <<<"$cw" || keep "can't tell if a process is in it"
    while IFS= read -r w; do
      [[ $w == "n$dp" || $w == "n$dp"/* ]] && keep "a process is in it"; done <<<"$cw"
  else
    keep "can't tell if a process is in it"
  fi
  # a git error is not a clean tree: keep the folder when git can't answer
  dirty=$(git -C "$d" status --porcelain --untracked-files=all 2>/dev/null) || keep "can't read its git status"
  [ -z "$dirty" ] || keep "it has uncommitted edits or untracked files"
  ahead=$(git -C "$d" rev-list --max-count=1 HEAD --not --remotes 2>/dev/null) || keep "can't tell if HEAD holds commits no remote branch has"
  [ -z "$ahead" ] || keep "HEAD holds commits no remote branch has"
  co=$(git -C "$base" worktree remove "$d" 2>&1) || keep "git worktree remove refused: $(tail -1 <<<"$co")"
  git -C "$base" worktree prune >/dev/null 2>&1 || true
  [ "${#recs[@]}" = 0 ] || rm -f "${recs[@]}"
  say "removed $d"; exit 0 ;;
stop)
  # a marker whose tmux session is gone, or is someone else's now, is stale: it goes, and sess reads rs-<name>
  slug "$1"; stale_marker "$1"
  sess "$1"
  if [ -f "$CF" ]; then
    url=$(cloud_url); rm -f "$CF" "$STATE/$1.prompt"
    say "forgot cloud $1; it keeps running until archived at $url (no API to stop it)"; exit 0
  fi
  # no events file: remote-session didn't start it, so a session of that name is someone else's, left alone
  [ -f "$EV" ] || { tm has-session -t "=$S" 2>/dev/null && fail "$S wasn't started by remote-session (it has no events file), so it's left alone"
    say "$1 was not running"; exit 0; }
  rm -f "$STATE/$1.pending" "$STATE/$1.drop-enter" "$STATE/$1.draft" "$STATE/$1.rc"
  rm -f "$STATE/$1.status" "$STATE/$1.status.tmp"   # also for a session already gone, which returns below
  st=$(state)
  [ "$st" = missing ] && { rm -f "$STATE/$1.plain"; say "$1 was not running"; exit 0; }   # a stopped session's marker goes, so a later session of that name is nobody's but its owner's
  [ "$st" = exited ] || end_claude
  how=$([ "$(state)" = exited ] && echo "claude exited" || echo "claude didn't exit; killed")
  # a kill keeps the last screen beside the events, so the reason can still be read
  rm -f "$STATE/$1.last-screen"; [ "$how" = "claude exited" ] || pane > "$STATE/$1.last-screen"
  tm kill-session -t "=$S"; rm -f "$STATE/$1.plain" "$STATE/$1.settings.json"
  rm -f "$STATE/$1.status" "$STATE/$1.status.tmp"   # claude writes once more as it ends
  say "stopped $1 ($how)" ;;
list)
  list_all ;;
reload)
  # --all: every Claude Code pane on the named server, the default server and each --socket ($2, one per line)
  if [ "$1" = --all ]; then
    reload_errors=$(mktemp "${TMPDIR:-/tmp}/rs-reload.XXXXXX") || fail "couldn't make a temporary file for reload diagnostics"
    trap 'rm -f "$reload_errors"' EXIT
    socks=$2 nodef=$3 seen=" " rc=0 cfg=$SOCK   # cfg: whether a socket was configured at entry, which makes the "" pass the default server
    for srv in "$SOCK" "" $socks; do
      [ -n "$srv" ] || [ -z "$nodef" ] || continue   # --no-default: never the default server
      case $seen in *" ${srv:-default} "*) continue ;; esac; seen+="${srv:-default} "; SOCK=$srv; dflt=""
      [ -n "$srv" ] || [ -z "$cfg" ] || dflt=1   # the default server, reached whatever $TMUX says; with nothing configured "" is the caller's own
      while IFS=$'\t' read -r sn pid pcmd pos mark; do
        [ -n "$sn" ] || continue
        if [ "$sn" = NOSERVER ]; then [ -z "$srv" ] || { echo "[$srv]: no tmux server there"; rc=5; }; continue; fi
        key=""; if [[ $sn == rs-* && -f "$STATE/${sn#rs-}.events" ]]; then key=${sn#rs-}; elif plain_ours "$sn" && [ -f "$STATE/$sn.events" ]; then key=$sn; fi
        if [ -n "$key" ]; then label=$key; else label="$sn:$pos"; fi
        [ -z "$srv" ] || label+=" [$srv]"
        if [ "$mark" = codex ]; then echo "$label: not Claude Code ($pcmd)"; continue; fi
        if ! claude_name "$pcmd" && ! { [ -n "$key" ] && claude_foreground "$pid"; }; then echo "$label: not Claude Code ($pcmd)"; continue; fi
        PT=$pid S=$sn EV=/dev/null; [ -z "$key" ] || EV=$STATE/$key.events
        reload_line "$label" "$reload_errors" || rc=5
      done < <(tm list-panes -a -F "#{session_name}"$'\t'"#{pane_id}"$'\t'"#{pane_current_command}"$'\t'"#{window_index}.#{pane_index}"$'\t'"#{@rs_cli}" 2>/dev/null || echo NOSERVER)
    done
    exit "$rc"
  fi
  sess "$1"; no_cloud "$1" reload
  [ -f "$EV" ] || fail "$S wasn't started by remote-session (it has no events file); reload --all reaches any Claude Code pane"
  [ "$(state)" = missing ] && fail "$1 is missing"
  reload_pane; echo "$1: $RL"
  case $RL in reloaded) exit 0 ;; skipped*) exit 1 ;; *) exit 5 ;; esac ;;
*) fail "unknown remote command $cmd" ;;
esac
