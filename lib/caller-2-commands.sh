# caller-2-commands.sh: the caller side of remote-session, part 2: checks the tmux socket name, looks for a session on this machine first, then runs the command
# (one `case $cmd in` branch each). Sourced last by bin/remote-session, so it runs at load time with the entry's arguments; every path ends in exit.
[ -z "$SOCK" ] || [[ $SOCK =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$ ]] || die "the tmux socket is a name, not a path: '$SOCK'"
while IFS= read -r s; do [ -z "$s" ] || [[ $s =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$ ]] || die "$CONF/tmux-socket-also takes tmux socket names, one a line: '$s'"; done <<<"$ALSO"
case $cmd in
  send|approve|deny|idle|clear|rc|reply|screen|stop) [ $# -eq 0 ] || here_first "$1" ;;
  reload) [ $# -ne 1 ] || [[ $1 == -* ]] || here_first "$1" ;;
esac
case $cmd in
  usage)
    json=""; [ $# -eq 0 ] || { [ $# -eq 1 ] && [ "$1" = --json ] || usage; json=1; }
    urc=0; out=$(remote usage) || urc=$?
    [ "$urc" = 0 ] || { [ -z "$out" ] || printf '%s\n' "$out" >&2; exit "$urc"; }
    usage_cmd "$out" "$json"; exit $? ;;
  preflight)
    model=$DEFAULT_MODEL home="" cli=claude model_given="" home_given=""
    while [ $# -gt 0 ]; do case $1 in
      # an alias or a model id, as start takes it; a value that is neither is refused here, before ssh (an empty one means none)
      --model) [ $# -ge 2 ] || usage
        [ -z "$2" ] || [[ $2 =~ ^[A-Za-z0-9][A-Za-z0-9._:-]*(\[[A-Za-z0-9]+\])?$ ]] || die "--model takes an alias or a model id: '$2'"
        model=$2 model_given=1; shift 2 ;;
      --home) [ $# -ge 2 ] || usage; home=$2 home_given=1; shift 2 ;;
      --cli) [ $# -ge 2 ] || usage; cli=$2; shift 2 ;; *) usage ;; esac; done
    case $cli in claude) ;; codex) [ -z "$model_given" ] || die "--model is not supported by preflight --cli codex"; model="" ;;
      *) die "--cli takes claude or codex" ;; esac
    echo "preflight on $HOST"
    remote preflight "$model" "$home" "$cli" "$home_given" ;;
  start)
    [ $# -ge 2 ] || usage; name=$1 dir=$2; shift 2
    # Resolve the CLI before reading CLI-specific options, regardless of their order.
    cli=claude scan=("$@")
    for ((ci=0; ci<${#scan[@]}; ci++)); do
      case ${scan[ci]} in
        --cli) [ "$((ci + 1))" -lt "${#scan[@]}" ] || die "--cli takes claude or codex"; ci=$((ci + 1)); cli=${scan[ci]} ;;
        --model|--advisor|--mode|--permission-mode|--title|--tmux-name|--session-name|--workspace|--resume|--allow|--agent|--plugin-dir|--secret|--settings|--effort|--add-dir) ci=$((ci + 1)) ;;
      esac
    done
    case $cli in claude|codex) ;; *) die "--cli takes claude or codex: '$cli'" ;; esac
    for ((ci=0; ci<${#scan[@]}; ci++)); do
      option=${scan[ci]}
      case $cli:$option in
        codex:--advisor|codex:--agent|codex:--allow|codex:--settings|codex:--plugin-dir|codex:--with-plugin|codex:--remote-control|codex:--title|codex:--session-name|codex:--secret|codex:--resume) die "$option doesn't support --cli codex" ;;
        claude:--effort|claude:--add-dir|claude:--network|claude:--no-tools) die "$option requires --cli codex" ;;
      esac
      case $option in --cli|--model|--advisor|--mode|--permission-mode|--title|--tmux-name|--session-name|--workspace|--resume|--allow|--agent|--plugin-dir|--secret|--settings|--effort|--add-dir) ci=$((ci + 1)) ;; esac
    done
    effort="" adirs="" nad=0 network="" no_tools=""
    model=$DEFAULT_MODEL mode="" prompt="" rc=off allow="" title="" plugin=off advisor="" resume="" tmuxname="" sname="" ws="" agent="" csettings="" pdirs="" npd=0 secrets=""
    [ "$cli" != codex ] || model=""
    while [ $# -gt 0 ]; do case $1 in
      --cli) shift 2 ;;
      --effort) [ $# -ge 2 ] || die "--effort takes lower-case letters"; [[ $2 =~ ^[a-z]+$ ]] || die "--effort takes lower-case letters: '$2'"; effort=$2; shift 2 ;;
      --add-dir) [ $# -ge 2 ] || die "--add-dir takes an absolute path on the host"
        [[ $2 == /* && $2 != *$'\n'* ]] || die "--add-dir takes an absolute path on the host: '$2'"
        [ "$nad" -lt 8 ] || die "--add-dir takes at most 8 paths"
        nad=$((nad + 1)); adirs+="${adirs:+$'\n'}$2"; shift 2 ;;
      --network) network=1; shift ;;
      --no-tools) no_tools=1; shift ;;
      # an alias or a model id, as cloud takes it; a value that is neither is refused here, before ssh
      --model) [ $# -ge 2 ] || usage   # an empty one means none, as before
        [ -z "$2" ] || [[ $2 =~ ^[A-Za-z0-9][A-Za-z0-9._:-]*(\[[A-Za-z0-9]+\])?$ ]] || die "--model takes an alias or a model id: '$2'"
        model=$2; shift 2 ;;
      # the advisor's model, an alias (opus, fable) or a model id; claude itself refuses one that can't advise the model
      --advisor) [ $# -ge 2 ] || usage; [[ $2 =~ ^[A-Za-z0-9][A-Za-z0-9._:-]*(\[[A-Za-z0-9]+\])?$ ]] || die "--advisor takes an alias or a model id: '$2'"
        advisor=$2; shift 2 ;;
      --mode|--permission-mode) [ $# -ge 2 ] || usage
        # the modes claude's --permission-mode takes (manual and dontAsk in the newer ones, default in the older)
        if [ "$cli" = codex ]; then
          case $2 in auto|default|plan) ;; *) die "--mode for Codex is auto, default or plan: '$2'" ;; esac
        else
          case $2 in auto|default|manual|acceptEdits|dontAsk|plan|bypassPermissions) ;; *) die "--mode is auto, default, manual, acceptEdits, dontAsk, plan or bypassPermissions: '$2'" ;; esac
        fi
        mode=$2; shift 2 ;;
      # off unless asked: every session it starts would otherwise register with Remote Control and send the owner a "ready" notice
      --remote-control) rc=on; shift ;; --no-remote-control) rc=off; shift ;;
      # deprecated alias (a caller still passes it): the host's with-plugin file names the plugin, merged into the folder's settings.local.json; not in the usage
      --with-plugin) plugin=on; shift ;;   # alias: removed in step 2
      # the session's name in Remote Control (the phone title); defaults to <host>-<name>
      --title) [ $# -ge 2 ] || usage; [ -n "$2" ] && [[ $2 != *$'\n'* ]] || die "--title takes one nonempty line"
        title=$2; shift 2 ;;
      # the tmux session's own name, in place of rs-<name>; a slug, and what send, idle, screen and stop take afterwards
      --tmux-name) [ $# -ge 2 ] || usage; namecheck --tmux-name "$2" 64
        [[ $2 != rs-* ]] || die "--tmux-name is not an rs- name: rs-<name> is what a start without it makes, and its records are named without the prefix"
        tmuxname=$2; shift 2 ;;
      # Claude Code's -n: the conversation's display name, which its -r resumes by
      --session-name) [ $# -ge 2 ] || usage; [ -n "$2" ] && [[ $2 != *$'\n'* ]] && [ "$(printf %s "$2" | wc -c)" -le 80 ] || die "--session-name takes one line of 1 to 80 bytes"
        sname=$2; shift 2 ;;
      # the session's folder is a worktree of the base clone for <dir>, a repo URL or a base's path
      --workspace) [ $# -ge 2 ] || usage; [ "$2" = provider-worktree ] || die "--workspace takes provider-worktree: '$2'"
        ws=$2; shift 2 ;;
      # an earlier conversation's id; no prompt is needed, the conversation is the start
      --resume) [ $# -ge 2 ] || usage; [[ $2 =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]] || die "--resume takes a session id (a uuid): '$2'"
        resume=$(printf %s "$2" | tr A-F a-f); shift 2 ;;   # claude names a conversation in lower case
      # a permission rule for this session only, such as 'Bash(make test)'; repeatable
      --allow) [ $# -ge 2 ] || usage
        [[ $2 =~ ^[A-Za-z]+(\([A-Za-z0-9\ *:._/-]*\))?$ ]] || die "--allow takes a rule like 'Bash(make test)': '$2'"
        allow+="${allow:+$'\n'}$2"; shift 2 ;;
      # claude's --agent: a name, checked like --model's characters
      --agent) [ $# -ge 2 ] || usage; [[ $2 =~ ^[A-Za-z0-9][A-Za-z0-9._:-]*$ ]] || die "--agent takes a name of letters, digits and ._:-: '$2'"
        agent=$2; shift 2 ;;
      # claude's --plugin-dir, repeatable: a path on the host, so only its shape is checked here, never this machine's disk
      --plugin-dir) [ $# -ge 2 ] || usage; [[ $2 == /* && $2 != *$'\n'* ]] || die "--plugin-dir takes an absolute path on the host: '$2'"
        [ "$npd" -lt 8 ] || die "--plugin-dir takes at most 8 paths"
        npd=$((npd + 1)); pdirs+="${pdirs:+$'\n'}$2"; shift 2 ;;
      # a tackroom scope, repeatable: only its name crosses to the host, checked against tackroom's own rule before any ssh
      --secret) [ $# -ge 2 ] || usage
        ( LC_ALL=C; [[ $2 =~ ^[a-z][a-z0-9-]*$ && $2 != *-login ]] ) || die "--secret takes a tackroom scope name (lower-case letters, digits and -, starting with a letter, not ending in -login): '$2'"
        [[ ,$secrets, == *",$2,"* ]] || secrets+="${secrets:+,}$2"; shift 2 ;;
      # the caller's settings, a file or inline JSON, read here and carried to the host as one compact JSON object
      --settings) [ $# -ge 2 ] || usage
        command -v python3 >/dev/null 2>&1 || die "--settings needs python3 on this machine to check the caller's settings"
        # the JSON goes to python3 on stdin, never as an argument: it may hold env values, and a process list shows arguments
        local_check='import json, sys
try:
    d = json.load(sys.stdin)
    assert isinstance(d, dict)
except Exception:
    sys.exit(1)
if not all(isinstance(d.get(k, {}), dict) for k in ("hooks", "permissions")):
    sys.exit(3)
print(json.dumps(d))'
        src=0
        if [ -f "$2" ]; then csettings=$(python3 -I -c "$local_check" 2>/dev/null < "$2") || src=$?
        else csettings=$(printf %s "$2" | python3 -I -c "$local_check" 2>/dev/null) || src=$?; fi
        [ "$src" != 3 ] || die "--settings: hooks and permissions must each be an object"
        [ "$src" = 0 ] && [ -n "$csettings" ] || die "--settings takes a JSON object, inline or in a file: '$2'"
        shift 2 ;;
      -) prompt=$(cat); shift ;; -*) usage ;; *) prompt=$1; shift ;; esac; done
    # Always name a mode: a host's shell may wrap claude with a mode of its own
    [ -n "$mode" ] || die "--mode is required (auto, default, manual, acceptEdits, dontAsk, plan or bypassPermissions); nothing picks one for you"
    if [ "$cli" = codex ]; then
      [ "$mode" != plan ] || { [ -z "$adirs" ] || die "--add-dir is not supported with --mode plan"; [ -z "$network" ] || die "--network is not supported with --mode plan"; }
      case $prompt in /*|!*) die "Codex prompt may not start with / or !" ;; esac
      ! bang_first "$prompt" || die "Codex prompt may not start with / or !"
      clean=$(printf %s "$prompt" | LC_ALL=C tr -d '\n\t') || die "the Codex prompt could not be checked"
      [[ $clean != *[[:cntrl:]]* ]] || die "Codex prompt may not hold control characters other than newline and tab"
    else plain_text "$prompt" "the prompt"
    fi
    # the wait for claude's prompt, in whole seconds; checked here, before any ssh, so a bad value starts nothing
    swait=${REMOTE_SESSION_START_WAIT:-180}
    [[ $swait =~ ^[1-9][0-9]*$ ]] && [ "$swait" -ge 10 ] && [ "$swait" -le 900 ] || die "REMOTE_SESSION_START_WAIT takes a whole number of seconds from 10 to 900: '$swait'"
    # Remote Control only when the caller passes --remote-control, named --title, else <host>-<session>, to be findable
    # on claude.ai and the phone.
    remote start "$name" "$dir" "$model" "$mode" "$prompt" "$rc" "${title:-$HOST-$name}" "$allow" "$advisor" "$resume" "$tmuxname" "$sname" "$ws" "$agent" "$csettings" "$plugin" "$HOST" "$RS_ROOT" "$pdirs" "$secrets" "$swait" "$cli" "$effort" "$adirs" "$network" "$no_tools" ;;
  send)
    [ $# -eq 2 ] || usage; name=$1
    text=$(text_arg "$2"); [ -n "$text" ] || die "nothing to send"
    plain_text "$text" "the message"
    remote send "$name" "$text" ;;
  reply)
    [ $# -eq 1 ] || usage; name=$1; namecheck name "$name" 5
    command -v python3 >/dev/null 2>&1 || { echo "remote-session: reply needs python3 on this machine, to decode and clean the reply" >&2; exit 5; }
    # the host answers "rs-reply: host <time asked> <seconds ago>", then the message in base64. Anything else is not a reply
    rrc=0; out=$(remote reply "$name") || rrc=$?
    [ "$rrc" = 0 ] || { [ -z "$out" ] || printf '%s\n' "$out" >&2; exit "$rrc"; }   # not a reply: stdout stays empty
    head1=$(sed -n 1p <<<"$out"); read -r tag kind asked_t ago_s <<<"$head1"
    # a cloud session started with --replies: "rs-reply: cloud <token> <n> <address>", then its page. The reply is fetched from git here
    if [ "$tag" = rs-reply: ] && [ "$kind" = cloud ]; then
      read -r _ _ ctok cn caddr extra <<<"$head1"
      [ -z "$extra" ] || { echo "remote-session: the host's answer to reply couldn't be read" >&2; exit 5; }
      cloud_reply "$name" "$ctok" "$cn" "$caddr" "$(sed -n 2p <<<"$out")"; exit $?
    fi
    [ "$tag" = rs-reply: ] && [ "$kind" = host ] && [[ $ago_s =~ ^[0-9]+$ ]] && [[ $asked_t =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] || { echo "remote-session: the host's answer to reply couldn't be read" >&2; exit 5; }
    text=$(sed -n 2p <<<"$out" | clean_reply) || { echo "remote-session: the host's answer to reply couldn't be read" >&2; exit 5; }
    printf '%s\n' "$text"
    echo "remote-session: the reply to the message sent $asked_t ($(ago_text "$ago_s") ago)" >&2 ;;
  approve)
    [ $# -eq 1 ] || { [ $# -eq 3 ] && [ "$2" = --expect ] && [ -n "$3" ]; } || usage   # an empty text would check nothing
    remote approve "$1" "${3:-}" ;;
  deny) [ $# -eq 1 ] || usage; remote deny "$1" ;;
  clear)
    [ $# -ge 1 ] || usage; name=$1; shift; older="" seen="" save=""
    while [ $# -gt 0 ]; do case $1 in
      --older-than) [ -z "$seen" ] && [ $# -ge 2 ] || usage; seen=1 older=$2; shift 2 ;;
      --save) [ -z "$save" ] && [ $# -ge 2 ] && [ -n "$2" ] || usage; save=$2; shift 2 ;;
      *) usage ;; esac; done
    [ -n "$seen" ] || usage
    [[ $older =~ ^[0-9]+$ ]] || die "--older-than takes a whole number of seconds: '$older'"
    # --save's file is on this machine, whichever host the session runs on: everything that can refuse it does so before the box is touched
    if [ -n "$save" ]; then
      command -v python3 >/dev/null 2>&1 || die "clear: --save needs python3"
      case $save in */*) folder=${save%/*}/ ;; *) folder=. ;; esac
      [ ! -e "$save" ] && [ ! -L "$save" ] || die "clear: won't overwrite $save"
      [ -d "$folder" ] || die "clear: no folder for $save"
    fi
    rc=0; out=$(remote clear "$name" "$older" ${save:+save}) || rc=$?
    b64=""
    if [ -n "$save" ]; then
      # the draft's marked line comes out on every exit, so it never reaches stdout or stderr
      b64=$(printf '%s\n' "$out" | sed -n 's/^rs-draft: //p'); out=$(printf '%s\n' "$out" | sed '/^rs-draft: /d')
      # the copy is written whenever the draft came, however the clear ended: a copy of a draft still in the box is harmless
      n=""; [ "$rc" != 0 ] || ! [[ $out =~ ^cleared\ ([0-9]+)\ characters$ ]] || n=${BASH_REMATCH[1]}
      wrote=0
      if [ -n "$b64" ]; then printf %s "$b64" | save_draft "$save" || wrote=$?
      elif [ -n "$n" ]; then wrote=1; fi   # cleared, and no draft came
      if [ "$wrote" != 0 ]; then
        if [ -z "$n" ]; then echo "remote-session: clear: could not save $save" >&2
        elif [ "$wrote" = 3 ]; then echo "remote-session: clear: won't overwrite $save" >&2; exit 5
        else echo "remote-session: clear: cleared $n characters but could not save $save" >&2; exit 5; fi
      fi
    fi
    [ -n "$out" ] && echo "$out"; exit "$rc" ;;
  rc)
    [ $# -ge 2 ] || usage; name=$1 want=$2; shift 2; title=""
    case $want in on|off) ;; state) [ $# -eq 0 ] || usage ;; *) usage ;; esac
    if [ "$want" = state ]; then
      rc=0; out=$(remote rc "$name" state "") || rc=$?
      [ -n "$out" ] && echo "$out"
      # the first word carries the code; the host may add one of its two notes after on or off, nothing else
      case "$out" in "${out%% *}"|"${out%% *} (menu open)"|"${out%% *} (last set by remote-session)") ;; *) exit 5 ;; esac
      case "${out%% *}:$rc" in on:0|off:1|unknown:2|missing:4) exit "$rc" ;; *) exit 5 ;; esac
    fi
    while [ $# -gt 0 ]; do
      case $1 in --title) [ -z "$title" ] && [ $# -ge 2 ] && [[ $2 == *[![:space:]]* ]] || usage; title=$2; shift 2 ;; *) usage ;; esac
    done
    [ -z "$title" ] || [ "$want" = on ] || usage
    # a newline or an escape in the title would be pasted into the prompt box and could submit more than /rename <title>
    [[ $title != *[[:cntrl:]]* ]] || die "--title may not hold a control character (a newline, a tab, an escape)"
    [ "$want" = on ] || title=$HOST-$name   # off's third word is unused; on with no title leaves the session's name alone
    rc=0; out=$(remote rc "$name" "$want" "$title") || rc=$?
    [ -n "$out" ] && echo "$out"; exit "$rc" ;;
  idle)
    # only the nine state words carry a state code; anything else is a failure, never "busy"
    # idle prints bare words only; a note after a word (as rc state has) would need the first-word match used there
    # --why adds one line after the word: where it came from
    why=""; [ $# -ne 2 ] || [ "$2" != --why ] || { why=why; set -- "$1"; }
    [ $# -eq 1 ] && [ "$1" != --why ] || usage; rc=0; out=$(remote idle "$1" $why) || rc=$?
    [ -n "$out" ] && echo "$out"
    [ -z "$why" ] || [[ $out != *$'\n'"source: "* ]] || out=${out%%$'\n'*}
    case "$out:$rc" in idle:0|busy:1|permission:2|exited:3|missing:4|typed:6|limit:7|dialog:9|question:9) exit "$rc" ;; *) exit 5 ;; esac ;;
  screen)
    [ $# -ge 1 ] || usage; name=$1; shift; lines=0 ghost="" seenl=""
    while [ $# -gt 0 ]; do
      case $1 in
        --ghost) [ -z "$ghost" ] || usage; ghost=ghost; shift ;;
        --lines) [ -z "$seenl" ] && [ $# -ge 2 ] || usage; seenl=1; lines=$2; shift 2 ;;
        *) usage ;;
      esac
    done
    [[ $lines =~ ^[0-9]+$ ]] || die "--lines takes a nonnegative integer: '$lines'"
    remote screen "$name" "$lines" $ghost ;;
  stop)   [ $# -eq 1 ] || usage; remote stop "$1" ;;
  workspace)
    [ $# -eq 2 ] || usage; namecheck name "$1" 5
    remote workspace "$1" "$2" ;;
  clean)
    [ $# -eq 1 ] || usage; [[ $1 == /* ]] || die "clean takes an absolute folder: '$1'"
    remote clean "$1" ;;
  cloud)
    [ $# -ge 2 ] || usage; name=$1 dir=$2; shift 2
    prompt="" clone="" github="" label="" model="" replies=""
    while [ $# -gt 0 ]; do case $1 in
      --clone) [ $# -ge 2 ] || usage; clone=$2; shift 2 ;;
      # the session pushes its replies to a branch of its repository, which reply reads
      --replies) replies=1; shift ;;
      --advisor) die "a cloud session cannot take an advisor; start it without --advisor" ;;
      --plugin-dir) die "--plugin-dir does not apply to a cloud session (it runs on claude.ai, not on a host)" ;;
      --secret) die "--secret does not apply to a cloud session (it runs on claude.ai, not on a host with tackroom)" ;;
      # an alias (opus, sonnet) or a model id such as claude-opus-5-5
      --model) [ $# -ge 2 ] || usage; [[ $2 =~ ^[A-Za-z0-9][A-Za-z0-9._:-]*(\[[A-Za-z0-9]+\])?$ ]] || die "--model takes an alias or a model id: '$2'"
        model=$2; shift 2 ;;
      # the origin the cloud session clones; only an https GitHub URL is recognised
      --github) [ $# -ge 2 ] || usage
        [[ $2 =~ ^https://github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+(\.git)?$ ]] || die "--github takes https://github.com/<owner>/<repo>: '$2'"
        github=$2; shift 2 ;;
      # the title in the claude.ai/code list; defaults to <name>. The phone form is "Given Name · role · project"
      --label) [ $# -ge 2 ] || usage; [ -n "$2" ] && [ "$(printf %s "$2" | wc -c)" -le 80 ] || die "--label takes 1 to 80 bytes"
        [[ $2 != *$'\n'* ]] || die "--label is one line"; label=$2; shift 2 ;;
      -) prompt=$(cat); shift ;; -*) usage ;; *) prompt=$1; shift ;; esac; done
    [ -n "$prompt" ] || die "a cloud session needs a prompt: it starts working on it at once"
    # never the account default: Opus for work that needs judgment, Sonnet for routine or cheap runs
    [ -n "$model" ] || die "--model is required (e.g. opus or sonnet, or a model id); nothing picks one for you"
    # a never-github that is there but can't be read as a file (mode 000, a folder) refuses the start: it is not an
    # empty list. Send the bytes without filtering: the host normalizes line endings before reading comments,
    # so a CR-only list beginning with a comment cannot lose every entry. No Python is needed on the caller.
    ng=$CONF/never-github never="" ngrc=0
    if [ -e "$ng" ] || [ -L "$ng" ]; then never=$(cat "$ng" 2>/dev/null) || ngrc=$?; [ "$ngrc" = 0 ] && [ -f "$ng" ] ||
      { echo "remote-session: can't read $ng, the list of repos that never go to GitHub; fix or remove it" >&2; exit 5; }; fi
    remote cloud "$name" "$dir" "$prompt" "$clone" "$github" "$label" "$never" "$model" "$replies" ;;
  login)
    # login <name> <provider>: start the provider's own sign-in; login <name> --paste: one line from stdin, typed into that pane
    # (it rides in the body remote() sends, never in an argument); login <name> --check: status, then closes the pane if it is that sign-in's own
    [ $# -eq 2 ] || usage; name=$1; namecheck name "$name" 5
    case $2 in
      claude|codex) remote login "$name" start "$2" ;;
      --check) remote login "$name" check ;;
      --paste) IFS= read -r line || true; [ -n "$line" ] || die "nothing to paste: --paste reads one line from stdin"
        plain_text "$line" "the pasted line"; remote login "$name" paste "" "$line" ;;
      *) usage ;;
    esac ;;
  list)   remote list ;;
  reload)
    all="" name="" socks="" nodef=""
    while [ $# -gt 0 ]; do case $1 in
      --all) all=1; shift ;;
      --no-default) nodef=1; shift ;;
      --socket) [ $# -ge 2 ] || usage; [[ $2 =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$ ]] || die "the tmux socket is a name, not a path: '$2'"
        socks+="${socks:+$'\n'}$2"; shift 2 ;;
      -*) usage ;; *) [ -z "$name" ] || usage; name=$1; shift ;; esac; done
    # one session by name, or every pane; --socket goes with --all
    if [ -n "$all" ]; then [ -z "$name" ] || usage; remote reload --all "$socks" "$nodef"
    else [ -n "$name" ] && [ -z "$socks" ] && [ -z "$nodef" ] || usage; remote reload "$name" ""; fi ;;
  *) usage ;;
esac
