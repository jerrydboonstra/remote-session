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
  codex_git_warn
}

# A Codex seat in a linked worktree writes objects and refs into the repository's common git folder, which lies outside its
# workspace; unless an --add-dir covers it, git commits and queue writes there fail ("Operation not permitted"). Warn, start anyway.
codex_git_warn() {
  local g a covered=""
  g=$(git -C "$d" rev-parse --git-common-dir 2>/dev/null) || return 0
  [ -n "$g" ] || return 0
  case $g in /*) ;; *) g=$d/$g ;; esac
  g=$(codex_path "$g") || return 0
  [[ $g == "$d"/* ]] && return 0
  while IFS= read -r a; do
    [ -n "$a" ] || continue
    [[ $g == "$a" || $g == "$a"/* ]] && covered=1
  done <<<"$adirs"
  [ -n "$covered" ] || echo "remote-session: this Codex session can't write the common git folder $g, so git commits and queue writes there will fail; it starts anyway. Add --add-dir $g" >&2
  return 0
}

codex_launch() {
  local trust effort_arg a
  trust="projects={$(codex_toml_string "$d")={trust_level=\"trusted\"}}"
  CODEX_ARGS=(--no-daemon -C "$d")
  case $mode in
    auto) CODEX_ARGS+=(--approve-for-me) ;;
    default) CODEX_ARGS+=(-s workspace-write -a on-request -c 'approvals_reviewer="user"') ;;
    plan) CODEX_ARGS+=(-s read-only -a on-request -c 'approvals_reviewer="user"') ;;
    *) fail "--mode for Codex is auto, default or plan" ;;
  esac
  [ -z "$model" ] || CODEX_ARGS+=(-m "$model")
  if [ -n "$effort" ]; then
    effort_arg="model_reasoning_effort=$(codex_toml_string "$effort")"
    CODEX_ARGS+=(-c "$effort_arg")
  fi
  while IFS= read -r a; do [ -z "$a" ] || CODEX_ARGS+=(--add-dir "$a"); done <<<"$adirs"
  [ -z "$network" ] || CODEX_ARGS+=(-c sandbox_workspace_write.network_access=true)
  CODEX_ARGS+=(-c "$trust" -c check_for_update_on_startup=false)
  [ -z "${no_tools:-}" ] || codex_tools_prepare
  launch="RS_EVENTS=$(printf %q "$EV") RS_STATUS=$(printf %q "$stf") codex $(printf '%q ' "${CODEX_ARGS[@]}")"
  # The shell, not Codex, writes this launch's completion. A fast exit cannot disappear between ps snapshots.
  launch+="; printf '%s\\n' \$? > $(printf %q "$STATE/$1.codex-exit")"
}

# Listing runs in the same login environment and folder as the TUI. Timeout kills only this probe's process group.
codex_tools_cli() {
  local line
  line="cd $(printf %q "$d") && exec codex $(printf '%q ' "${CODEX_ARGS[@]}" "$@")"
  codex_tools_host "$line"
}
codex_tools_host() {
  python3 -I -c '
import os, signal, subprocess, sys
p = subprocess.Popen(["bash", "-lc", sys.argv[1]], stdin=subprocess.DEVNULL,
                     stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, start_new_session=True)
try:
    output, _ = p.communicate(timeout=20)
except subprocess.TimeoutExpired:
    try: os.killpg(p.pid, signal.SIGKILL)
    except ProcessLookupError: pass
    try: p.communicate(timeout=2)
    except subprocess.TimeoutExpired: p.stdout.close()
    sys.exit(1)
if p.returncode:
    sys.exit(1)
sys.stdout.buffer.write(output)
' "$1"
}

# A removed or unreadable feature is not proof that this CLI can disable it.
codex_tools_feature_check() {
  awk '
    NF >= 3 && $2 != "removed" && ($NF == "true" || $NF == "false") {
      if ($1 == "apps") apps=1
      if ($1 == "plugins") plugins=1
    }
    END {
      if (!apps) print "--no-tools: Codex feature missing: apps"
      if (!plugins) print "--no-tools: Codex feature missing: plugins"
      exit (!apps || !plugins)
    }'
}

# Only fields used by startup leave the parser; the CLI can also return environment values and authentication metadata.
codex_tools_read() {
  python3 -I -c '
import json, re, sys
try:
    data = json.load(sys.stdin)
    rows = data
    if not isinstance(rows, list): raise ValueError()
    result = []
    for row in rows:
        name = row["name"]
        enabled = row["enabled"]
        if not isinstance(name, str): raise ValueError()
        if not re.fullmatch(r"[A-Za-z0-9_-]+", name):
            print("remote-session: --no-tools: MCP server name cannot be used in a bare override: " + json.dumps(name, ensure_ascii=True), file=sys.stderr)
            sys.exit(2)
        if not isinstance(enabled, bool): raise ValueError()
        record = {"name": name, "enabled": enabled}
        transport = row["transport"]
        if not isinstance(transport, dict) or transport.get("type") not in ("stdio", "streamable_http"): raise ValueError()
        if transport["type"] == "stdio":
            command, args = transport["command"], transport["args"]
            if not isinstance(command, str) or not command or not isinstance(args, list) or not all(isinstance(a, str) for a in args): raise ValueError()
            record["transport"] = {"type": "stdio", "command": command, "args": args}
        result.append(record)
    print(json.dumps(result))
except (ValueError, TypeError, KeyError):
    sys.exit(1)
' "$1"
}
codex_tools_keys() {
  python3 -I -c '
import json, sys
for row in json.load(sys.stdin):
    if row["enabled"]:
        print(row["name"])
'
}
codex_tools_enabled() {
  python3 -I -c 'import json, sys; print(", ".join(row["name"] for row in json.load(sys.stdin) if row["enabled"]))'
}

codex_tools_prepare() {
  local help features detail servers plugged name
  local off=() names=()
  help=$(codex_tools_cli --help) || fail "--no-tools: Codex help could not be read"
  grep -q -- '--disable' <<<"$help" || fail "--no-tools: Codex does not advertise --disable"
  features=$(codex_tools_cli features list) || fail "--no-tools: Codex features could not be read"
  detail=$(codex_tools_feature_check <<<"$features") || fail "$detail"
  # Listed once with features on, only so the process check knows the commands of the servers they bring.
  plugged=$(codex_tools_cli mcp list --json | codex_tools_read mcp) || fail "--no-tools: MCP server list could not be read"
  # Features go off before the listing, so a plugin's server is gone before anything tries to override it.
  for name in apps plugins browser_use browser_use_external computer_use in_app_browser; do CODEX_ARGS+=(--disable "$name"); done
  servers=$(codex_tools_cli mcp list --json | codex_tools_read mcp) || fail "--no-tools: MCP server list could not be read"
  CODEX_TOOL_SERVERS=$(python3 -I -c 'import json, sys; print(json.dumps(sum(map(json.loads, sys.argv[1:]), [])))' "$plugged" "$servers") || fail "--no-tools: MCP server check could not be read"
  # A server already off gets no override: for a built-in one (not in the user's config), Codex refuses it.
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    names+=("$name"); off+=(-c "mcp_servers.$name.enabled=false")
  done < <(codex_tools_keys <<<"$servers")
  [ "${#names[@]}" -gt 0 ] || return 0
  # Codex is the judge of which enabled server it cannot turn off; ask each one only after the set is refused.
  if ! codex_tools_cli "${off[@]}" mcp list --json >/dev/null; then
    for name in "${names[@]}"; do
      codex_tools_cli -c "mcp_servers.$name.enabled=false" mcp list --json >/dev/null \
        || fail "--no-tools: Codex cannot turn off MCP server: $name"
    done
    fail "--no-tools: Codex refused the MCP server overrides"
  fi
  CODEX_ARGS+=("${off[@]}")
}

# Inspect only descendants of this session. Diagnostics contain a server name or PID, never a process command line.
codex_tools_process_check() {
  local pids pid args result again
  pids=$(codex_processes) || { echo 'tool process tree could not be read'; return 1; }
  [ -n "$pids" ] || { echo 'tool process tree could not be read'; return 1; }
  while IFS= read -r pid; do
    [[ $pid =~ ^[0-9]+$ ]] || { echo 'tool process tree could not be read'; return 1; }
    if ! args=$(ps -p "$pid" -o args= 2>/dev/null) || [ -z "$args" ]; then
      again=$(ps -A -o pid= 2>/dev/null) || { echo 'tool process tree could not be read'; return 1; }
      if [ -z "$again" ] || grep -qvE '^[[:blank:]]*[0-9]+[[:blank:]]*$' <<<"$again"; then
        echo 'tool process tree could not be read'; return 1
      fi
      # A live child can be reparented out of the session tree; check the whole host before skipping it.
      if ! grep -qE "^[[:blank:]]*$pid[[:blank:]]*$" <<<"$again"; then continue; fi
      echo "tool process $pid could not be read"; return 1
    fi
    result=$(printf '%s\0%s' "$CODEX_TOOL_SERVERS" "$args" | python3 -I -c '
import json, os, re, shlex, sys
try:
    servers, line = sys.stdin.buffer.read().decode().split("\0", 1)
    words = shlex.split(line)
    if not words: raise ValueError()
    # Codex, its shell launcher and their option values are not tool processes.
    executable = os.path.basename(words[0])
    for server in json.loads(servers):
        transport = server.get("transport", {})
        if transport.get("type") != "stdio": continue
        command = os.path.basename(transport["command"])
        # ps flattens argument boundaries, including a shell command passed as one argument.
        expected = shlex.split(" ".join(transport["args"]))
        for index, word in enumerate(words[:2]):
            if os.path.basename(word) != command: continue
            if words[index+1:index+1+len(expected)] == expected:
                print(server["name"]); sys.exit(1)
    if executable not in ("codex", "bash", "sh", "zsh"):
        for word in words:
            name = os.path.basename(word)
            if re.fullmatch(r"(node_repl|cua_repl|codex_app)(\.[a-z]+)?", name) or re.fullmatch(r"mcp([_-]server)?(\.[a-z]+)?", name):
                print(name); sys.exit(1)
except (ValueError, KeyError, TypeError):
    sys.exit(2)
') || { echo "tool process $pid is still on or unreadable${result:+: $result}"; return 1; }
  done <<<"$pids"
}
codex_tools_verify() {
  local rows enabled detail
  rows=$(codex_tools_cli mcp list --json | codex_tools_read mcp) || fail "--no-tools: MCP server list could not be read after start"
  enabled=$(codex_tools_enabled <<<"$rows") || fail "--no-tools: MCP server check could not be read"
  [ -z "$enabled" ] || fail "--no-tools: MCP servers still enabled: $enabled"
  detail=$(codex_tools_process_check) || fail "--no-tools: $detail"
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

# One process snapshot, for reporting only. Every pane with a pid is a root. tmux 3.8a gives no pid for a dead pane
# (remain-on-exit), or for one whose program runs on without its terminal (?). With no pid at all, the snapshot is empty if
# every pane is dead, else it can't be read. $2, or 0: the status when a ? is left out. The last field is comm, no arguments.
codex_snapshot() {
  local owner=$1 id roots snapshot part=0
  id=${owner#*/}; id=${id%%/*}
  roots=$(tm list-panes -s -t "$id" -F '#{?pane_pid,#{pane_pid},#{?pane_dead,dead,?}}' 2>/dev/null) || return 1
  [ -n "$roots" ] || return 1   # a server going away can answer nothing and exit 0
  if [[ $roots != *[0-9]* ]]; then [[ $roots != *'?'* ]]; return; fi
  [[ $roots != *'?'* ]] || part=${2:-0}
  roots=$(sed '/^[0-9]/!d' <<<"$roots") || return 1
  snapshot=$(LC_ALL=C TZ=UTC ps -A -o pid= -o ppid= -o lstart= -o comm= 2>/dev/null) || return 1
  # debt: repeated parent scans can be quadratic in a long chain; bounded by the host process table. Upgrade to a child queue.
  # roots on one line: macOS awk refuses a -v value that holds a newline, and a window with two panes gives two pids
  awk -v roots="${roots//$'\n'/ }" '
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
    }' <<<"$snapshot" || return 1
  return "$part"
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
  local snapshot
  snapshot=$(codex_snapshot "$owner") || return 1
  [ -n "$snapshot" ] || return 1
  cut -f1 <<<"$snapshot"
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
  local n=$1 owner=$2 why=$3 snapshot known=0 remains i status=0
  snapshot=$(codex_snapshot "$owner" 3) || known=$?
  codex_kill "$owner" "$why" || true
  codex_exists "$owner" || status=$?
  if [ "$status" != 1 ]; then echo "remote-session: couldn't end Codex session $n" >&2; return 1; fi
  # Remove only this stop's files now: a new session created during the reporting wait keeps its files.
  if [ "$why" = stop ]; then
    rm -f "$STATE/$n.pending" "$STATE/$n.drop-enter" "$STATE/$n.draft" "$STATE/$n.rc" "$STATE/$n.status" "$STATE/$n.status.tmp" "$STATE/$n.last-screen" "$STATE/$n.plain" "$STATE/$n.settings.json" "$STATE/$n.startfail" "$STATE/$n.codex-exit"
  fi
  case $known in
    0) ;;
    3) echo "remote-session: couldn't check every pane for processes left by $n" >&2 ;;
    *) echo "remote-session: couldn't check for processes left by $n" >&2; return 0 ;;
  esac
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
# Refuse an unmarked window with Codex and no Claude; only @rs_cli selects the Codex reader or sender.
codex_unmarked() {
  local row=${1:-} name mark server id created snapshot pid stamp comm
  if [ -z "$row" ]; then row=$(codex_query "=$S:") || return 1; fi
  IFS='|' read -r name mark server id created <<<"$row"
  [ "$name" = "$S" ] && [ -z "$mark" ] || return 1
  codex_valid_owner "$server/$id/$created" || return 1
  snapshot=$(codex_snapshot "$server/$id/$created") || return 1
  [ -n "$snapshot" ] || return 1
  while IFS=$'\t' read -r pid stamp comm; do
    [[ $pid =~ ^[0-9]+$ ]] && [ -n "$stamp" ] && [ -n "$comm" ] || return 1
    claude_name "$comm" && return 1
  done <<<"$snapshot"
  codex_alive
}
codex_gate() {
  local n=${1:-} route rc=0 owner
  # shellcheck disable=SC2154  # cmd is the entry's command word, set before the host body runs
  case $cmd in start|cloud|list|login|preflight|usage|workspace|clean) return 0 ;; reload) [ "$n" != --all ] || return 0 ;; esac
  [[ $n =~ $NAME_RE ]] || return 0
  route=$(codex_lookup "$n") || rc=$?
  if [ "$rc" = 1 ]; then
    case $cmd in
      idle|send)
        if (sess "$n" >/dev/null 2>&1 && codex_unmarked); then
          fail "$n runs Codex but was not started by remote-session start --cli codex; restart it that way to use idle or send with it"
        fi ;;
    esac
    return 0
  fi
  [ "$rc" != 5 ] || return 0
  [ "$rc" = 0 ] || fail "$n: session kind couldn't be read"
  case $cmd in
    screen) return 0 ;;
    idle)
      SOCK=$(sed -n '1p' <<<"$route"); dflt=$(sed -n '2p' <<<"$route"); S=$(sed -n '3p' <<<"$route")
      codex_idle "${2:-}"; exit 0 ;;
    send)
      SOCK=$(sed -n '1p' <<<"$route"); dflt=$(sed -n '2p' <<<"$route"); S=$(sed -n '3p' <<<"$route")
      codex_send "$n" "${2:-}" ;;
    stop)
      SOCK=$(sed -n '1p' <<<"$route"); dflt=$(sed -n '2p' <<<"$route"); S=$(sed -n '3p' <<<"$route"); owner=$(sed -n '4p' <<<"$route")
      codex_end "$n" "$owner" stop || fail "$n: Codex session was not ended"
      say "stopped $n (codex session ended)"; exit 0 ;;
    clear|rc|approve|deny|reload|reply) fail "$n is a Codex session; $cmd doesn't support Codex yet" ;;
  esac
}
codex_list_state() {
  local row rc=0 name mark server id created
  row=$(codex_query "=$S:") || rc=$?
  [ "$rc" != 2 ] || { echo "remote-session: $1: session kind couldn't be read" >&2; return 5; }
  IFS='|' read -r name mark server id created <<<"$row"
  if [ "$rc" = 0 ] && [ "$name" = "$S" ] && [ "$mark" = codex ]; then
    if codex_alive; then echo codex; else echo exited; fi
  elif [ "$rc" = 0 ] && codex_unmarked "$row"; then echo 'codex?'
  else state; fi
}
# 0: Codex found; 1: a readable process list has no Codex; 2: the probe could not answer.
codex_alive() {
  local pid comm args pids again uncertain=''
  pids=$(codex_processes) || return 2
  [ -n "$pids" ] || return 2
  while IFS= read -r pid; do
    [[ $pid =~ ^[0-9]+$ ]] || return 2
    if ! comm=$(ps -p "$pid" -o comm= 2>/dev/null) || [ -z "$comm" ]; then
      again=$(codex_processes) || return 2
      [ -n "$again" ] || return 2
      # A process can end between the snapshot and its detail read. Only a readable new list proves that.
      if grep -qxF "$pid" <<<"$again"; then uncertain=1; fi
      continue
    fi
    case ${comm##*/} in
      codex) return 0 ;;
      node)
        if ! args=$(ps -p "$pid" -o args= 2>/dev/null) || [ -z "$args" ]; then
          again=$(codex_processes) || return 2
          [ -n "$again" ] || return 2
          if grep -qxF "$pid" <<<"$again"; then uncertain=1; fi
          continue
        fi
        [[ $args =~ (^|[/[:space:]])codex([/[:space:].-]|$) ]] && return 0 ;;
    esac
  done <<<"$pids"
  [ -z "$uncertain" ] || return 2
  return 1
}

codex_idle_read() {
  local p alive=0
  codex_alive || alive=$?
  case $alive in
    1) echo exited; return 0 ;;
    0) ;;
    *) echo "remote-session: $S: Codex processes couldn't be read" >&2; return 5 ;;
  esac
  p=$(pane) || { echo "remote-session: $S: Codex screen couldn't be read" >&2; return 5; }
  codex_screen <<<"$p"
}
codex_ready_read() {
  local kind
  kind=$(codex_idle_read) || return 5
  if [ "$kind" = ready ]; then
    sleep 0.5 # hold: a second ready reading keeps the first draw of a turn from looking idle.
    kind=$(codex_idle_read) || return 5
  fi
  printf '%s\n' "$kind"
}
codex_idle() {
  local why=${1:-} kind word rc
  kind=$(codex_ready_read) || exit 5
  case $kind in
    ready) word=idle; rc=0 ;; busy) word=busy; rc=1 ;; approval) word=permission; rc=2 ;;
    exited) word=exited; rc=3 ;; typed) word=typed; rc=6 ;; *) word=dialog; rc=9 ;;
  esac
  echo "$word"
  [ "$why" != why ] || echo "source: screen, $kind"
  exit "$rc"
}

# One set of bounds for state, composer text and the conversation above it. A tall draft can hide the status.
codex_screen() {
  awk -v mode="${1:-}" '
    function rule(s) { return s ~ /^[[:space:]]*(─|━)(─|━)*[[:space:]]*$/ }
    { lines[NR]=$0; if ($0 ~ /^›/) mark=NR; if ($0 !~ /^[[:space:]]*$/) last=NR }
    END {
      all=""; for (i=1;i<=NR;i++) all=all "\n" lines[i]
      # The selected choice identifies the current menu, even when an approval quotes an earlier notice.
      first_choice = lines[mark] ~ /^› 2\. Use existing model[[:blank:]]*$/ ? mark-1 : mark
      retirement = mark && all ~ / retires on / &&
        lines[first_choice] ~ /^[[:blank:]]*(› )?1\. Try new model[[:blank:]]*$/ &&
        lines[first_choice+1] ~ /^[[:blank:]]*(› )?2\. Use existing model[[:blank:]]*$/
      # A last-line key hint establishes a menu before status-like words in quoted commands can count.
      if (lines[last] ~ /[Pp]ress enter to confirm or esc to cancel|enter (confirm|continue) · esc (skip|cancel)/) {
        if (mode == "--composer" || mode == "--conversation") exit
        if (all ~ /Hooks need review/ && all ~ /3\. Continue without trusting/) print "hooks"
        else if (all ~ /Trust this folder\?/) print "trust"
        else if (all ~ /Choose how you want to use Codex\./) print "login"
        else if (all ~ /Update available ·/ && lines[last] ~ /enter continue · esc skip/) print "update"
        else if (retirement) print "model-retirement"
        else if (mark && lines[mark] ~ /^› [0-9]+\. / && lines[last] ~ /[Pp]ress enter to confirm or esc to cancel/) print "approval"
        else print "unknown"
        exit
      }
      top=mark>1 && rule(lines[mark-1]); bottom=0; status=0
      for (i=mark+1; mark && i<=NR; i++) if (rule(lines[i])) bottom=i
      for (i=(bottom ? bottom+1 : mark+1); mark && i<=NR; i++) {
        if (lines[i] ~ /[[:alnum:]][[:alnum:]._-]*.*·[[:space:]]*[~\/]/) status=i
        else if (lines[i] ~ /^[[:space:]]*[[:alnum:]][[:alnum:]._-]*[[:space:]]/ && lines[i+1] ~ /^[[:space:]]*·[[:space:]]*[~\/]/) status=i
      }
      composer = mark && (status || (top && bottom))
      if (composer) {
        end=bottom ? bottom-1 : status-1; body=""
        for (i=mark; i<=end; i++) {
          line=lines[i]
          if (i==mark) sub(/^› ?/, "", line); else sub(/^  /, "", line)
          if (line !~ /^[[:space:]]*$/) body=body (body=="" ? "" : "\n") line
        }
        empty = body=="" || body=="Ask Codex to do anything"
        typed = !empty || !status
        if (mode == "--composer") { print empty ? "" : body; exit }
        if (mode == "--conversation") {
          end=top ? mark-2 : mark-1
          for (i=1; i<=end; i++) print lines[i]
          exit
        }
        if (mode == "--draft" && typed) { print "typed"; exit }
        above=0; hint=0
        for (i=mark-1; i>0; i--) if (lines[i] !~ /^[[:space:]]*$/ && !(i==mark-1 && top)) { above=i; break }
        # debt: a quote of this row indented 4 spaces reads busy too; the safe way round.
        queued = above && lines[above] ~ /^    shift\+← edit last queued message[[:space:]]*$/
        for (i=bottom+1; bottom && i<=NR; i++) if (lines[i] ~ /^[[:space:]]*tab to queue message[[:space:]]*$/) hint=1
        if (mode == "--queue") {
          block=0; n=0; row=""
          if (queued) {
            block=2
            for (i=above-1; i>0; i--) {
              if (lines[i] ~ /^• Queued follow-up inputs[[:space:]]*$/) { block=1; break }
              if (lines[i] ~ /^  ↳ /) { if (!n++) row=substr(lines[i], index(lines[i], "↳ ") + length("↳ ")) }
              else if (lines[i] !~ /^(    |[[:space:]]*$)/) break
            }
          }
          printf "%d %d %d %d %d %d\n%s\n%s\n", hint, (status>0), (above>0), (above && lines[above] ~ /esc close/), block, n, top ? lines[mark-1] : "", row
          exit
        }
        busy=queued || hint; count=0
        for (i=mark-1; i>0 && count<6; i--) {
          line=lines[i]
          if (line ~ /^[[:space:]-]*$/ || rule(line)) continue
          count++
          # A bullet/banner delimiter accepts any elapsed form; unfamiliar numeric brackets fail toward busy.
          if (line ~ /^[[:space:]]*•/ && line ~ /\(.*•[[:space:]]*esc to interrupt\)|\[.*•[[:space:]]*esc to interrupt\]/) busy=1
          if (line ~ /\([^()]*[0-9][^()]*esc to interrupt[^()]*\)|\[[^][]*[0-9][^][]*esc to interrupt[^][]*\]/) busy=1
          if (count == 1 && line ~ /^[[:space:]]*•.*…[[:space:]]*$/) busy=1
        }
        # Only the last key-hint line can be the early-turn footer, never a model/folder/title line.
        if (last>mark && lines[last] ~ /^[[:space:]]*(← for agents ·[[:space:]]*)?esc to interrupt([[:space:]]*·|[[:space:]]*$)/) busy=1
        print busy ? "busy" : (typed ? "typed" : "ready"); exit
      }
      if (mode == "--composer" || mode == "--conversation") exit
      if (all ~ /Hooks need review/ && all ~ /3\. Continue without trusting/) print "hooks"
      else if (all ~ /Trust this folder\?/) print "trust"
      else if (all ~ /Choose how you want to use Codex\./) print "login"
      else if (all ~ /Update available ·/ && lines[last] ~ /enter continue · esc skip/) print "update"
      else if (retirement) print "model-retirement"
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
        model-retirement) fail "codex stopped at a model retirement notice. Pass --model or change the default model in Codex's configuration" ;;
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

codex_millis() { python3 -I -c 'import time; print(time.monotonic_ns() // 1000000)'; }

# A resize during a capture disables comparisons with the baseline; busy and approval remain independent proof.
codex_frame() {
  local before after
  before=$(tm display-message -p -t "${PT:-=$S:}" '#{pane_width}x#{pane_height}' 2>/dev/null) || before=''
  CODEX_FRAME=$(pane) || return 1
  after=$(tm display-message -p -t "${PT:-=$S:}" '#{pane_width}x#{pane_height}' 2>/dev/null) || after=''
  CODEX_SIZE=''
  if [ "$before" = "$after" ] && [[ $after =~ ^[0-9]+x[0-9]+$ ]]; then CODEX_SIZE=$after; fi
}

CODEX_LIKE='import re, sys, unicodedata
def cells(text):
    return sum(0 if unicodedata.combining(c) or unicodedata.category(c) == "Cf" else 2 if unicodedata.east_asian_width(c) in "WF" else 1 for c in text)
def like(text, first, lead, width):
    if not text or not first.startswith(text):
        return False
    word = re.match(r"\s+(\S+)", first[len(text):])
    return text == first or cells(lead + text) >= width or bool(word and cells(lead + text + " " + word[1]) > width)
def firstline(message):
    return next((line.strip() for line in message.splitlines() if line.strip()), "")
'

# No prompt or screen is saved. NUL separates fields after send has rejected control bytes.
codex_sent() {
  local message=$1 before=$2 after=$3 before_size=$4 after_size=$5 old new
  case $(codex_screen <<<"$after") in ready|typed|busy) ;; *) return 1 ;; esac
  [ -z "$(codex_screen --composer <<<"$after")" ] || return 1
  old=$(codex_screen --conversation <<<"$before")
  new=$(codex_screen --conversation <<<"$after")
  printf '%s\0%s\0%s\0%s\0%s' "$message" "$old" "$new" "$before_size" "$after_size" | python3 -I -c "$CODEX_LIKE"'
message, old, new, old_size, new_size = sys.stdin.buffer.read().decode().split("\0")
if old_size != new_size or not re.fullmatch(r"[0-9]+x[0-9]+", new_size):
    sys.exit(1)
width = int(new_size.split("x")[0])
first = firstline(message)
def matches(line):
    if not line.startswith("›"):
        return False
    text = line[1:].strip()
    short = re.fullmatch(r"\[Pasted Content ([0-9]+) chars\]", text)
    if short:
        return int(short[1]) == len(message)
    return like(text, first, "› ", width)
previous = old.splitlines()
current = new.splitlines()
sent = [line for line in current if line.startswith("›")]
if not sent or not matches(sent[-1]) or sum(map(matches, current)) <= sum(map(matches, previous)):
    sys.exit(1)
head = [line for line in previous if line.strip()][:2]
compact = lambda text: "".join(text.split())
if len(head) == 2 and compact(new).find(compact("".join(head)), 1) >= 0:
    sys.exit(1)
sys.exit(0)
'
}

# Queued: a whole block whose last entry is like ours, and that the reading before Tab did not already show.
codex_queued() {
  printf '%s\0' "$@" | python3 -I -c "$CODEX_LIKE"'
message, old, new, old_size, new_size = sys.stdin.buffer.read().decode().split("\0")[:5]
def read(facts):
    head, rule, row = (facts.split("\n") + ["", ""])[:3]
    hint, status, above, menu, block, count = map(int, head.split())
    return above, block, count, bool(rule.strip()) and like(row.strip(), firstline(message), "  ↳ ", cells(rule.strip())), bool(rule.strip())
before, now = read(old), read(new)
ok = old_size == new_size and re.fullmatch(r"[0-9]+x[0-9]+", new_size) and now[1] == 1 and now[3]
sys.exit(not (ok and before[0] and before[4] and before[1] != 2 and (before[2] < now[2] or not before[3])))
'
}

codex_owned() {
  local body=$1 message=$2
  [[ $body =~ ^\[Pasted\ Content\ [0-9]+\ chars\]$ ]] && return 0
  body=$(printf %s "$body" | tr -d '[:space:]')
  message=$(printf %s "$message" | tr -d '[:space:]')
  [ -n "$body" ] && [[ $message == *"$body"* ]] && return 0
  return 1
}

# A clipped draft can look like an approval: a confirmation hint anywhere in our input makes that proof ambiguous.
codex_approval_safe() {
  local message letters=ressentertoconfirmoresctocancel
  message=$(printf %s "$1" | tr -d '[:space:]') || return 1
  [[ $message == *[Pp]"$letters"* ]] && return 1
  # If tr leaves multibyte whitespace, match the hint with Bash's locale rules.
  if [[ $message == *[[:space:]]* ]]; then
    local hint='[Pp]' remaining=$letters
    while [ -n "$remaining" ]; do
      hint+="[[:space:]]*${remaining:0:1}"
      remaining=${remaining:1}
    done
    [[ $message =~ $hint ]] && return 1
  fi
  return 0
}

codex_send() {
  local n=$1 prompt=$2 first blanks clean kind body count rc=0 baseline size
  blanks=${prompt%%[![:space:]]*}; first=${prompt#"$blanks"}
  clean=$(printf %s "$prompt" | LC_ALL=C tr -d '\n\t') || fail "$n: the Codex message could not be checked. Nothing was typed"
  if [ -z "$first" ] || bang_first "$prompt" || [[ $first = /* || $clean == *[[:cntrl:]]* ]]; then
    echo 'remote-session: Codex send requires plain text, without a leading / or ! or control characters other than newline and tab' >&2
    exit 64
  fi
  type_lock codex-send || busy_typing
  kind=$(codex_ready_read) || exit 5
  if [[ $kind = ready || $kind = typed || $kind = busy ]]; then
    codex_frame || fail "$n: Codex screen couldn't be read"
    kind=$(codex_screen <<<"$CODEX_FRAME")
  fi
  case $kind in
    ready|busy|typed)
      body=$(codex_screen --composer <<<"$CODEX_FRAME")
      if [ "$kind" = typed ] || [ -n "$body" ]; then
        count=$(printf %s "$body" | utf8_count)
        if [[ $body =~ ^\[Pasted\ Content\ ([0-9]+)\ chars\]$ ]]; then count=${BASH_REMATCH[1]}; fi
        fail "$n has a draft in its prompt box ($count characters); nothing was sent"
      fi ;;
    approval) fail "$n is at a permission prompt; read the screen before sending" ;;
    exited) fail "$n has exited; nothing was sent" ;;
    *) echo "remote-session: $n has a dialog or unknown screen; read it before sending" >&2; exit 9 ;;
  esac
  baseline=$CODEX_FRAME; size=$CODEX_SIZE
  # A last word opening with @ or $ opens a menu that a key would pick from; a space keeps it shut.
  [[ ! $prompt =~ (^|[[:space:]])[@\$][^[:space:]]*$ ]] || prompt+=' '
  codex_type "$n" send "$baseline" "$size" "$kind" || rc=$?
  exit "$rc"
}

codex_type() {
  local n=$1 delivery=${2:-start} baseline=${3:-} size=${4:-} began=${5:-} p kind start now entered="" retried="" sent_at=0 drawn="" body='' have_drawn='' alive
  local facts before='' before_size='' ended_at=''  # before: set once Tab is pressed
  if [ "$delivery" = start ]; then type_lock codex-start || busy_typing; fi
  put "$prompt"
  start=$(codex_millis)
  # hold: Codex requires at least 0.3 seconds between the bracketed paste and Enter.
  sleep 0.3
  while :; do
    if [ "$delivery" = send ]; then
      alive=0; codex_alive || alive=$?
      if [ "$alive" = 1 ]; then echo 'remote-session: codex exited before the message was confirmed' >&2; return 5; fi
      if [ "$alive" != 0 ]; then echo "remote-session: $n: Codex processes couldn't be read" >&2; return 5; fi
      codex_frame || { echo "remote-session: $n: Codex screen couldn't be read" >&2; return 5; }
      p=$CODEX_FRAME; kind=$(codex_screen <<<"$p"); body=$(codex_screen --composer <<<"$p")
    else p=$(pane); kind=$(codex_screen --draft <<<"$p"); fi
    now=$(codex_millis)
    if [ "$delivery" = send ]; then
      if [ -z "$entered" ]; then
        if [[ $kind = typed || $kind = busy ]] && codex_owned "$body" "$prompt"; then
          facts=$(codex_screen --queue <<<"$p")
          if [[ $facts = 1* ]]; then
            drawn=$body; have_drawn=1; before=$facts; before_size=$CODEX_SIZE
            tm send-keys -t "${PT:-=$S:}" Tab; entered=1
          elif [ "$kind" = typed ]; then
            # Began busy: Enter once two readings 0.5 s apart show that the turn has ended.
            if [ "$began" = busy ]; then
              if [[ $facts != "0 1 1 0 0 "* ]]; then ended_at=''
              elif [ -z "$ended_at" ]; then ended_at=$now
              elif [ "$((now - ended_at))" -ge 500 ]; then began=ready; baseline=$p; size=$CODEX_SIZE
              fi
            fi
            if [ "$began" != busy ]; then
              drawn=$body; have_drawn=1
              tm send-keys -t "${PT:-=$S:}" Enter; entered=1; sent_at=$now
            fi
          else ended_at=''
          fi
        else ended_at=''
        fi
      elif [ -n "$before" ]; then
        # After Tab only a queued entry counts: any other proof can belong to the running turn.
        if [ "$kind" = busy ] && [ -z "$body" ] && codex_queued "$prompt" "$before" "$(codex_screen --queue <<<"$p")" "$before_size" "$CODEX_SIZE"; then
          say "queued (it was busy)"; return 0
        fi
      else
        if { [ "$kind" = approval ] && codex_approval_safe "$prompt"; } || { [ "$kind" = busy ] && [ -z "$body" ]; } || codex_sent "$prompt" "$baseline" "$p" "$size" "$CODEX_SIZE"; then
          say "sent the message"; return 0
        fi
        if [ "$kind" = typed ] && [ "$body" = "$drawn" ] && [ -z "$retried" ] && [ "$((now - sent_at))" -ge 2000 ]; then
          tm send-keys -t "${PT:-=$S:}" Enter; retried=1
        fi
      fi
      if [ "$((now-start))" -ge 20000 ]; then
        if [ -n "$have_drawn" ] && [ "$body" = "$drawn" ]; then
          echo 'remote-session: not confirmed: the text is still in the box' >&2
        elif { [ "$kind" = typed ] || [ "$kind" = busy ]; } && codex_owned "$body" "$prompt" && { [ -z "$have_drawn" ] || ! [[ $body =~ ^\[Pasted\ Content\ [0-9]+\ chars\]$ ]]; }; then
          echo 'remote-session: not confirmed: the text is still in the box' >&2
        elif [ "$kind" = ready ] || { [ "$kind" = busy ] && [ -z "$body" ]; }; then
          echo 'remote-session: not confirmed: the box is empty; read the screen before sending again' >&2
        else echo 'remote-session: not confirmed: the screen shows something else; read it before sending again' >&2; fi
        [ -z "$before" ] || [ "$kind" != approval ] || echo 'remote-session: a permission prompt is up, and Codex drops a draft when one opens: the text may be lost' >&2
        return 5
      fi
    elif [ -z "$drawn" ]; then
      if [ "$kind" = typed ]; then
        drawn=1; tm send-keys -t "${PT:-=$S:}" Enter; entered=1; sent_at=$now
        type_unlock
      fi
    elif [ -n "$entered" ]; then
      case $kind in ready|busy|approval) say "sent the prompt"; return 0 ;; esac
      if [ "$kind" = typed ] && [ -z "$retried" ] && [ "$((now - sent_at))" -ge 2000 ]; then
        type_lock codex-start || busy_typing
        # Re-read under the lock: an approval that replaced the draft must never get an Enter.
        p=$(pane); kind=$(codex_screen --draft <<<"$p")
        [ "$kind" != typed ] || tm send-keys -t "${PT:-=$S:}" Enter
        type_unlock; retried=1
      fi
    fi
    if [ "$delivery" = start ]; then
      [ "$((now - start))" -lt 20000 ] || { type_unlock; fail "codex prompt was not confirmed in 20s"; }
      codex_alive || { type_unlock; fail "codex exited before confirming the prompt"; }
    fi
    sleep 0.1
  done
}
codex_prompt() { codex_type "$1" start; }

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
  [ -z "${no_tools:-}" ] || codex_tools_verify
  say "started $1 in $d (codex)"
  [ -z "$prompt" ] || codex_prompt "$1"
}

codex_list_line() {
  local word
  word=$(codex_list_state "$1") || return 5
  printf '%s %s%s\n' "$1" "$word" "${2:+ $2}"
}

# hand_started_kind <session id>: claude or codex when one runs in any pane of the session (as the pane's own program or below its
# shell), by claude_name and codex_alive. 1: neither. 2: the process list couldn't be read
hand_started_kind() {
  local owner snapshot pid stamp comm rc=0
  if ! { owner=$(tm display-message -p -t "$1" '#{pid}/#{session_id}/#{session_created}' 2>/dev/null) && codex_valid_owner "$owner"; }; then
    tm has-session -t "$1" 2>/dev/null || return 1; return 2
  fi
  snapshot=$(codex_snapshot "$owner") || { tm has-session -t "$1" 2>/dev/null || return 1; return 2; }
  [ -n "$snapshot" ] || return 1   # a pane whose program ended (remain-on-exit) is in no process list: it runs neither
  while IFS=$'\t' read -r pid stamp comm; do claude_name "$comm" && { echo claude; return 0; }; done <<<"$snapshot"
  CODEX_CREATED=$owner codex_alive || rc=$?
  case $rc in 0) echo codex ;; 1) return 1 ;; *) return 2 ;; esac
}
# hand_started_lines <socket note> <rows>: a line `<tmux name> hand-started claude|codex<note>` for each row ("<session id>", a tab,
# the name) whose session runs one. The name's space, tab, | and control characters print as ?. Read only: it types nothing and
# writes nothing. A session whose processes can't be read gets a warning on stderr and no line; the exit code stays as it was
hand_started_lines() {
  local id name kind rc
  while IFS=$'\t' read -r id name; do
    [ -n "$id" ] || continue
    rc=0; kind=$(hand_started_kind "$id" </dev/null) || rc=$?
    name=${name//[[:space:][:cntrl:]|]/?}
    case $rc in
      0) printf '%s hand-started %s%s\n' "$name" "$kind" "${1:+ $1}" ;;
      2) echo "remote-session: $name: hand-started session's processes couldn't be read" >&2 ;;
    esac
  done <<<"$2"
  return 0
}
# hand_started_local: with no tmux-socket-also, the chosen server's sessions that list shows no other line for
hand_started_local() {
  local dflt="" id n rows=""
  while IFS=$'\t' read -r id n; do
    case $n in rs-*|"") continue ;; esac
    plain_ours "$n" || rows+="$id"$'\t'"$n"$'\n'
  done < <(tm list-sessions -F '#{session_id}'$'\t''#{session_name}' 2>/dev/null)
  hand_started_lines "" "$rows"
}
# hand_started_pass <server> <socket path> <rows>: one server of tmux-socket-also's scan. Those scanned: the
# chosen one and each one the file names. tmux's default server, which list also looks at (-) for our own older sessions, only
# when the file names it too (by any name with that socket path)
hand_started_pass() {
  local a named=""
  if [ "$1" = - ]; then
    for a in ${ALSO:-}; do [ "$(panes_of "$a" | awk -F'\t' 'NR == 1 { print $3 }')" != "$2" ] || named=1; done
    [ -n "$named" ] || return 0
  fi
  ( use_server "$1"; hand_started_lines "(${2##*/} socket)" "$3" ) || :
}
