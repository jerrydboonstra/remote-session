# Codex's opt-in launch, screen contract and process ownership. Definitions only; no config is edited.
codex_toml_string() {
  local v=$1
  v=${v//\\/\\\\}; v=${v//\"/\\\"}
  printf '"%s"' "$v"
}

# Compare filesystem identity in both directions as well as canonical strings: case aliases can name the same folder.
codex_related() {
  local a=$1 b=$2 cur
  cur=$a
  while :; do
    if [ "$cur" -ef "$b" ]; then return 0; fi
    [ "$cur" != / ] || break
    cur=${cur%/*}; [ -n "$cur" ] || cur=/
  done
  cur=$b
  while :; do
    if [ "$cur" -ef "$a" ]; then return 0; fi
    [ "$cur" != / ] || break
    cur=${cur%/*}; [ -n "$cur" ] || cur=/
  done
  return 1
}

# Preserve canon's final newline until control validation; ordinary command substitution would trim a newline in the path.
codex_path() {
  local path
  path=$(canon "$1" && printf '.') || return 1
  path=${path%.}; path=${path%$'\n'}
  [[ $path != *[[:cntrl:]]* ]] || return 1
  printf '%s' "$path"
}

codex_start_dir() {
  d=$(codex_path "$d") || fail "Codex canonical start folder is unreadable or holds control characters"
  start_dir_ok "$d"
}

codex_check() {
  local a protected home state config extra=""
  codex_start_dir
  bounded 20 bash -lc 'command -v codex' >/dev/null 2>&1 || fail "codex missing from the login shell's PATH; nothing was started"
  home=$(canon "$HOME"); state=$(canon "$STATE"); config=$(canon "$RCF")
  while IFS= read -r a; do
    [ -n "$a" ] || continue
    [[ $a == /* && $a != *[[:cntrl:]]* ]] || fail "--add-dir takes an absolute folder without control characters"
    a=$(codex_path "$a") || fail "--add-dir canonical folder is unreadable or holds control characters"
    [ -d "$a" ] || fail "--add-dir is not a folder: $a"
    # Same start_dir_ok boundaries, with the option named in every refusal.
    [ "$a" != "$home" ] && [[ $a == "$RUNS"/* || $a == "$home"/* ]] || fail "--add-dir is outside the allowed start folders: $a"
    for protected in "$state" "$config" "$(canon "$HOME/.codex")" "$(canon "$HOME/.ssh")"; do
      [[ $a != "$protected" && $a != "$protected"/* && $protected != "$a"/* ]] || fail "--add-dir overlaps protected folder $protected: $a"
      ! codex_related "$a" "$protected" || fail "--add-dir overlaps protected folder $protected: $a"
    done
    extra+="${extra:+$'\n'}$a"
  done <<<"$adirs"
  adirs=$extra
}

codex_launch() {
  local trust effort_arg a
  trust="projects={$(codex_toml_string "$d")={trust_level=\"trusted\"}}"
  launch="RS_EVENTS=$(printf %q "$EV") RS_STATUS=$(printf %q "$stf") codex --no-daemon -C $(printf %q "$d")"
  case $mode in
    auto) launch+=' --approve-for-me' ;;
    default) launch+=' -s workspace-write -a on-request' ;;
    plan) launch+=' -s read-only -a on-request' ;;
    *) fail "--mode for Codex is auto, default or plan" ;;
  esac
  [ -z "$model" ] || launch+=" -m $(printf %q "$model")"
  if [ -n "$effort" ]; then
    effort_arg="model_reasoning_effort=$(codex_toml_string "$effort")"
    launch+=" -c $(printf %q "$effort_arg")"
  fi
  while IFS= read -r a; do [ -z "$a" ] || launch+=" --add-dir $(printf %q "$a")"; done <<<"$adirs"
  [ -z "$network" ] || launch+=' -c sandbox_workspace_write.network_access=true'
  launch+=" -c $(printf %q "$trust") -c check_for_update_on_startup=false"
  # The shell, not Codex, writes this launch's completion. A fast exit cannot disappear between ps snapshots.
  launch+="; printf '%s\\n' \$? > $(printf %q "$STATE/$1.codex-exit")"
}

# Session identity is server pid/id/creation time; panes may be split or respawned without changing it.
codex_valid_owner() { [[ $1 =~ ^[0-9]+/\$[0-9]+/[0-9]+$ ]]; }
codex_query() {
  local row rc attempt
  for attempt in $(seq 0 20); do
    rc=0
    row=$(tm display-message -p -t "$1" '#{session_name}|#{@rs_cli}|#{pid}|#{session_id}|#{session_created}' 2>&1) || rc=$?
    if [ "$rc" = 0 ]; then printf '%s\n' "$row"; return 0; fi
    case $row in
      *'server exited unexpectedly'*|*'lost server'*)
        # A last-session stop can disconnect this query while tmux exits. Only these errors get a bounded recheck.
        [ "$attempt" -lt 20 ] || return 2
        sleep 0.1 ;; # poll: at most 2 seconds for a definite answer.
      *"can't find session"*|*'no server running'*|*'no sessions'*|*'error connecting'*'No such file or directory'*|*'failed to connect'*'No such file or directory'*) return 1 ;;
      *) return 2 ;;
    esac
  done
}

# 0: that session exists; 1: it is gone (including a different server or reused id); 2: tmux cannot say.
codex_exists() {
  local owner=$1 id row name mark server created got rc=0
  id=${owner#*/}; id=${id%%/*}
  row=$(codex_query "$id") || rc=$?
  [ "$rc" = 0 ] || return "$rc"
  IFS='|' read -r name mark server id created <<<"$row"
  [ -n "$name" ] || return 1
  got=$server/$id/$created
  codex_valid_owner "$got" || return 2
  [ "$got" = "$owner" ]
}
codex_create() {
  local owner rc=0
  owner=$(tm new-session -P -F '#{pid}/#{session_id}/#{session_created}' -d -s "$S" -x 200 -y 50 -c "$d" "$(cd_or_gone "$d")${scrub}exec bash -l" \; set-option -t "=$S:" @rs_cli codex </dev/null 2>/dev/null) || rc=$?
  if codex_valid_owner "$owner"; then
    CODEX_CREATED=$owner; MADE=$S
    PT=${owner#*/}; PT=${PT%%/*}:
  elif [ "$rc" = 0 ]; then MADE=$S; fi
  [ "$rc" = 0 ] && [ -n "${CODEX_CREATED:-}" ] || fail "couldn't create and mark the Codex session $S"
}
# The only two conditional termination forms allowed by tm(): marked stop, or creation-owned failed start.
codex_kill() {
  local owner=$1 why=$2 id format='#{pid}/#{session_id}/#{session_created}' expected=$1
  codex_valid_owner "$owner" || return 1
  id=${owner#*/}; id=${id%%/*}
  if [ "$why" = stop ]; then format='#{@rs_cli}/'"$format"; expected=codex/$owner; fi
  tm if-shell -F -t "$id" "#{==:$format,$expected}" "kill-session -t $id" '' >/dev/null 2>&1
}

# One process snapshot, for reporting only. Every pane is a root. The command field is comm, never arguments.
codex_snapshot() {
  local owner=$1 id roots snapshot
  id=${owner#*/}; id=${id%%/*}
  roots=$(tm list-panes -s -t "$id" -F '#{pane_pid}' 2>/dev/null) || return 1
  [ -n "$roots" ] || return 1
  snapshot=$(LC_ALL=C TZ=UTC ps -A -o pid= -o ppid= -o lstart= -o comm= 2>/dev/null) || return 1
  # debt: repeated parent scans can be quadratic in a long chain; bounded by the host process table. Upgrade to a child queue.
  awk -v roots="$roots" '
    { parent[$1]=$2; stamp[$1]=$3 " " $4 " " $5 " " $6 " " $7
      row=$0; for(i=1;i<=7;i++) sub(/^[[:space:]]*[^[:space:]]+[[:space:]]*/, "", row)
      gsub(/[[:cntrl:]]/, "?", row); command[$1]=row }
    END {
      n=split(roots,r,/[[:space:]]+/); for(i=1;i<=n;i++) {
        if(r[i] !~ /^[0-9]+$/) exit 1
        if(r[i] in parent) seen[r[i]]=1
      }
      changed=1; while(changed) { changed=0
        for(pid in parent) if((parent[pid] in seen) && !(pid in seen)) {seen[pid]=1;changed=1}
      }
      for(pid in seen) print pid "\t" stamp[pid] "\t" command[pid]
    }' <<<"$snapshot"
}
codex_processes() {
  local owner=${CODEX_CREATED:-} row name mark server id created
  if [ -z "$owner" ]; then
    row=$(codex_query "=$S:") || return 1
    IFS='|' read -r name mark server id created <<<"$row"
    [ "$name" = "$S" ] || return 1
    owner=$server/$id/$created
  fi
  codex_valid_owner "$owner" || return 1
  codex_snapshot "$owner" | cut -f1
}
codex_identity() {
  LC_ALL=C TZ=UTC ps -p "$1" -o stat= -o lstart= 2>/dev/null |
    awk '$1 !~ /Z/ && NF >= 6 {print $2 " " $3 " " $4 " " $5 " " $6}'
}
codex_survivors() {
  local rows=$1 pid stamp command now out=''
  while IFS=$'\t' read -r pid stamp command; do
    [[ $pid =~ ^[0-9]+$ ]] && [ -n "$stamp" ] || continue
    now=$(codex_identity "$pid") || continue
    [ "$now" = "$stamp" ] || continue
    out+="${out:+, }$pid (${command##*/})"
  done <<<"$rows"
  printf '%s' "$out"
}
codex_end() {
  local n=$1 owner=$2 why=$3 snapshot known=1 remains i status=0
  snapshot=$(codex_snapshot "$owner") || known=''
  codex_kill "$owner" "$why" || true
  codex_exists "$owner" || status=$?
  if [ "$status" != 1 ]; then echo "remote-session: couldn't end Codex session $n" >&2; return 1; fi
  # Remove only this stop's files now: a new session created during the reporting wait keeps its files.
  if [ "$why" = stop ]; then
    rm -f "$STATE/$n.pending" "$STATE/$n.drop-enter" "$STATE/$n.draft" "$STATE/$n.rc" "$STATE/$n.status" "$STATE/$n.status.tmp" "$STATE/$n.last-screen" "$STATE/$n.plain" "$STATE/$n.settings.json" "$STATE/$n.startfail" "$STATE/$n.codex-exit"
  fi
  if [ -z "$known" ]; then echo "remote-session: couldn't check for processes left by $n" >&2; return 0; fi
  for i in $(seq 1 50); do
    remains=$(codex_survivors "$snapshot"); [ -n "$remains" ] || break
    sleep 0.1
  done
  [ -z "$remains" ] || echo "remote-session: still running after $n ended: $remains" >&2
  return 0
}

# sess mutates routing; probing in a subshell leaves today's unmarked command path untouched.
codex_lookup() {
  (
    local n=$1 row rc=0 name mark server id created
    # A sess refusal belongs to today's command path; suppress this probe's copy and let that path print it once.
    sess "$n" >/dev/null 2>&1
    row=$(codex_query "=$S:") || rc=$?
    [ "$rc" = 0 ] || return "$rc"
    IFS='|' read -r name mark server id created <<<"$row"
    [ "$name" = "$S" ] && [ "$mark" = codex ] || return 1
    codex_valid_owner "$server/$id/$created" || return 2
    printf '%s\n' "$SOCK" "$dflt" "$S" "$server/$id/$created"
  )
}
codex_gate() {
  local n=${1:-} route rc=0 owner
  case $cmd in start|cloud|list|preflight|workspace|clean) return 0 ;; reload) [ "$n" != --all ] || return 0 ;; esac
  [[ $n =~ $NAME_RE ]] || return 0
  route=$(codex_lookup "$n") || rc=$?
  [ "$rc" != 1 ] && [ "$rc" != 5 ] || return 0
  [ "$rc" = 0 ] || fail "$n: session kind couldn't be read"
  case $cmd in
    screen) return 0 ;;
    stop)
      SOCK=$(sed -n '1p' <<<"$route"); dflt=$(sed -n '2p' <<<"$route"); S=$(sed -n '3p' <<<"$route"); owner=$(sed -n '4p' <<<"$route")
      codex_end "$n" "$owner" stop || fail "$n: Codex session was not ended"
      say "stopped $n (codex session ended)"; exit 0 ;;
    idle|send|clear|rc|approve|deny|reload) fail "$n is a Codex session; $cmd doesn't support Codex yet" ;;
  esac
}
codex_list_state() {
  local row rc=0 name mark server id created
  row=$(codex_query "=$S:") || rc=$?
  [ "$rc" != 2 ] || { echo "remote-session: $1: session kind couldn't be read" >&2; return 5; }
  IFS='|' read -r name mark server id created <<<"$row"
  if [ "$rc" = 0 ] && [ "$name" = "$S" ] && [ "$mark" = codex ]; then
    if codex_alive; then echo codex; else echo exited; fi
  else state; fi
}
codex_alive() {
  local pid comm args
  while IFS= read -r pid; do
    comm=$(ps -p "$pid" -o comm= 2>/dev/null) || continue
    case ${comm##*/} in
      codex) return 0 ;;
      node) args=$(ps -p "$pid" -o args= 2>/dev/null) || continue
        [[ $args =~ (^|[/[:space:]])codex([/[:space:].-]|$) ]] && return 0 ;;
    esac
  done < <(codex_processes)
  return 1
}

# Prints only the fields this adapter consumes. A status below the LAST › distinguishes a composer from a menu,
# even when the draft itself quotes menu hints. Wrapping can put the folder on a later status line.
codex_screen() {
  awk '
    { lines[NR]=$0; if ($0 ~ /^›/) mark=NR; if ($0 !~ /^[[:space:]]*$/) last=NR }
    END {
      status=""; for (i=mark+1; mark && i<=NR; i++) status=status " " lines[i]
      all=""; for (i=1;i<=NR;i++) all=all "\n" lines[i]
      # A last-line key hint establishes a menu before status-like words in quoted commands can count.
      if (lines[last] ~ /[Pp]ress enter to confirm or esc to cancel|enter (confirm|continue) · esc (skip|cancel)/) {
        if (all ~ /Hooks need review/ && all ~ /3\. Continue without trusting/) print "hooks"
        else if (all ~ /Trust this folder\?/) print "trust"
        else if (all ~ /Choose how you want to use Codex\./) print "login"
        else if (all ~ /Update available ·/ && lines[last] ~ /enter continue · esc skip/) print "update"
        else if (mark && lines[mark] ~ /^› [0-9]+\. / && lines[last] ~ /[Pp]ress enter to confirm or esc to cancel/) print "approval"
        else print "unknown"
        exit
      }
      composer = mark && status ~ /[[:alnum:]][[:alnum:]._-]*.*·[[:space:]]*[~\/]/
      if (composer) {
        if (lines[mark] != "› Ask Codex to do anything") { print "typed"; exit }
        busy=0; for (i=1;i<mark;i++) if (lines[i] ~ /esc to interrupt/) busy=1
        print busy ? "busy" : "ready"; exit
      }
      if (all ~ /Hooks need review/ && all ~ /3\. Continue without trusting/) print "hooks"
      else if (all ~ /Trust this folder\?/) print "trust"
      else if (all ~ /Choose how you want to use Codex\./) print "login"
      else if (all ~ /Update available ·/ && lines[last] ~ /enter continue · esc skip/) print "update"
      else if (mark && lines[mark] ~ /^› [0-9]+\. / && lines[last] ~ /[Pp]ress enter to confirm or esc to cancel/) print "approval"
      else print "unknown"
    }'
}

codex_wait() {
  local n=$1 start now p kind hooks="" update="" seen=""
  start=$(date +%s)
  while :; do
    p=$(pane)
    if [ -f "$STATE/$n.codex-exit" ]; then
      fail "codex exited (code $(cat "$STATE/$n.codex-exit")): $p"
    fi
    if codex_alive; then
      seen=1; kind=$(codex_screen <<<"$p")
      case $kind in
        ready) return 0 ;;
        hooks)
          if [ -z "$hooks" ]; then
            tm send-keys -t "${PT:-=$S:}" -l 3; hooks=1
            echo "remote-session: $callhost: Codex hooks were not trusted; run /hooks in Codex there once" >&2
          fi ;;
        update)
          if [ -z "$update" ]; then tm send-keys -t "${PT:-=$S:}" Escape; update=1; fi ;;
        trust) fail "codex stopped at Trust this folder?; the one-launch trust was not taken" ;;
        login) fail "codex stopped at a login screen" ;;
      esac
    elif [ -n "$seen" ]; then fail "codex exited: $p"; fi
    now=$(date +%s)
    if [ "$((now - start))" -ge "$swait" ]; then
      printf '%s\n' "$p" > "$STATE/$n.startfail"
      fail "codex showed an unknown screen; saved to $STATE/$n.startfail"
    fi
    sleep 0.1
  done
}

codex_millis() { python3 -c 'import time; print(time.monotonic_ns() // 1000000)'; }

codex_prompt() {
  local n=$1 p kind start now entered="" retried="" sent_at=0 drawn=""
  type_lock codex-start || busy_typing
  put "$prompt"
  start=$(codex_millis)
  # hold: Codex requires at least 0.3 seconds between the bracketed paste and Enter.
  sleep 0.3
  while :; do
    p=$(pane); kind=$(codex_screen <<<"$p"); now=$(codex_millis)
    if [ -z "$drawn" ]; then
      if [ "$kind" = typed ]; then
        drawn=1; tm send-keys -t "${PT:-=$S:}" Enter; entered=1; sent_at=$now
        type_unlock
      fi
    elif [ -n "$entered" ]; then
      case $kind in ready|busy|approval) say "sent the prompt"; return 0 ;; esac
      if [ "$kind" = typed ] && [ -z "$retried" ] && [ "$((now - sent_at))" -ge 2000 ]; then
        type_lock codex-start || busy_typing
        # Re-read under the lock: an approval that replaced the draft must never get an Enter.
        p=$(pane); kind=$(codex_screen <<<"$p")
        [ "$kind" != typed ] || tm send-keys -t "${PT:-=$S:}" Enter
        type_unlock; retried=1
      fi
    fi
    [ "$((now - start))" -lt 20000 ] || { type_unlock; fail "codex prompt was not confirmed in 20s"; }
    codex_alive || { type_unlock; fail "codex exited before confirming the prompt"; }
    sleep 0.1
  done
}

codex_start() {
  local status=0
  codex_exists "$CODEX_CREATED" || status=$?
  [ "$status" = 0 ] || fail "the created Codex session $1 disappeared or could not be checked"
  stf=$STATE/$1.status
  rm -f "$STATE/$1.status" "$STATE/$1.status.tmp"
  codex_launch "$1"
  tm send-keys -t "$PT" -l "$launch"
  tm send-keys -t "$PT" Enter
  codex_wait "$1"
  say "started $1 in $d (codex)"
  [ -z "$prompt" ] || codex_prompt "$1"
}

codex_list_line() {
  local word
  word=$(codex_list_state "$1") || return 5
  printf '%s %s%s\n' "$1" "$word" "${2:+ $2}"
}
