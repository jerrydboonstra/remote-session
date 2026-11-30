# The status mod: a Claude Code mod that only sessions started here load. It writes what the session is doing to the file
# RS_STATUS names, and state_why reads it before the events and the screen. This file holds definitions only (it sorts first).
# MOD_MIN: the oldest Claude Code that gets the mod
MOD_MIN=2.1.287
# mod_on <claude --version line>: whether this start loads the mod
mod_on() {
  [ "${REMOTE_SESSION_STATE_SOURCE:-auto}" != screen ] || return 1
  local v a b c x y z
  v=$(grep -m1 -oE '[0-9]+\.[0-9]+\.[0-9]+' <<<"$1") || return 1
  IFS=. read -r a b c <<<"$v"; IFS=. read -r x y z <<<"$MOD_MIN"
  (( 10#$a > x || (10#$a == x && (10#$b > y || (10#$b == y && 10#$c >= z))) ))
}
# launch_flags <with-mod: 1 or empty>: sets launch, the one interactive claude command line (RS_EVENTS= stays first among the assignments: the
# screen reads look below it). It reads start's variables; every flag is added here, each value through printf %q
launch_flags() {
  local env="RS_EVENTS=$(printf %q "$EV")" tail=""
  if [ -n "$1" ]; then env+=" RS_STATUS=$(printf %q "$stf")"; tail=" --plugin-dir $(printf %q "$STATE/mod")"; fi
  # --plugin-dir, the caller's paths, after the mod's
  local pd; [ -z "${udirs:-}" ] || while IFS= read -r pd; do tail+=" --plugin-dir $(printf %q "$pd")"; done <<<"$udirs"
  # CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION, when the host's shell sets it, wins over the settings file's false
  launch="$env DISABLE_AUTOUPDATER=1 CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION=false claude$mflag --permission-mode $(printf %q "$mode") --settings $(printf %q "$settings")$rcflag$tail"
  # --secret: tackroom on this host puts each scope's value in the variable its config names. `tackroom run` pipes the command's
  # output through its masking filter and claude needs a terminal, so sh puts both back on the pane's: nothing is masked
  [ -z "${secrets:-}" ] || launch="tackroom run $(printf %q "$secrets") -- sh -c 'exec \"\$0\" \"\$@\" >/dev/tty 2>&1' env $launch"
}
# check_secrets: each of start's --secret scopes (secrets, comma joined) is one tackroom on this host lists, before anything is
# made. `tackroom status` prints "<scope> <store> <state>" and no value (tackroom 0.1.1's docs/contract.md, status); its exit
# code also covers scopes not asked for, so only the asked scopes' lines count
check_secrets() {
  [ -n "${secrets:-}" ] || return 0
  local s st why tmo=""
  bash -lc 'command -v tackroom' >/dev/null 2>&1 </dev/null || fail "--secret $secrets: no tackroom on $callhost's login shell PATH; nothing was started"
  command -v timeout >/dev/null 2>&1 && tmo="timeout 60"
  st=$($tmo bash -lc 'tackroom status' 2>&1 </dev/null) || true
  for s in ${secrets//,/ }; do
    ! grep -qE "^$s [a-z0-9-]+ (ok|deprecated|moved-ok)\$" <<<"$st" || continue
    why=$(grep -m1 -E "^$s [a-z0-9-]+ moved-failed\$|^tackroom: .*scope ($s|-)(:| |\$)" <<<"$st") || why=""
    fail "--secret $s: tackroom on $callhost has no usable scope of that name${why:+ ($why)}; nothing was started"
  done
}
# check_plugin_dirs: start's --plugin-dir paths (udirs), each a folder or a .zip on this host; run before anything is made
check_plugin_dirs() {
  local pd; [ -n "$udirs" ] || return 0
  while IFS= read -r pd; do
    [ "$(canon "$pd")" != "$(canon "$STATE/mod")" ] || fail "--plugin-dir $pd is remote-session's own status mod; nothing was started"
    [ -d "$pd" ] || { [ -f "$pd" ] && [[ $pd == *.zip ]]; } || fail "--plugin-dir $pd is not a directory or .zip on $callhost; nothing was started"
  done <<<"$udirs"
}
# plugin_refusal: why claude refused --plugin-dir, read below the launch line; fails when it didn't
plugin_refusal() {
  local seen; seen=$(tm capture-pane -p -J -S - -t "=$S:" | sed -n '/RS_EVENTS=/,$p')
  if grep -qF "unknown option '--plugin-dir'" <<<"$seen"; then echo "this claude doesn't take --plugin-dir"
  elif grep -qE 'disableSideloadFlags|--plugin-dir is disabled by your organization' <<<"$seen"; then echo "this host's managed settings refuse --plugin-dir (disableSideloadFlags)"
  else return 1; fi
}
# tackroom_died <pane text>: tackroom ends without starting claude when it can't read a value: stop with its line, not the whole wait
tackroom_died() {
  local l
  [ -n "${secrets:-}" ] && l=$(sed -n '/RS_EVENTS=/,$p' <<<"$1" | grep -m1 -E '^tackroom: (store |scope [a-z0-9-]+ not set up)') && ! claude_alive || return 0
  tm kill-session -t "=$S"; fail "--secret: claude didn't start: $l; stopped it"
}
# claude_foreground <pane id>: a claude among that pane's foreground processes, as under `tackroom run`, where tmux names the
# wrapper's shell instead; one in the background, behind an editor, say, doesn't count
claude_foreground() {
  local tty st comm
  tty=$(tm display -p -t "$1" '#{pane_tty}' 2>/dev/null); [ -n "$tty" ] || return 1
  while read -r st comm; do [[ $st == *+* ]] && claude_name "$comm" && return 0; done < <(ps -t "${tty#/dev/}" -o stat= -o comm= 2>/dev/null)
  return 1
}
# install_mod <dir>: the mod's three files, each moved into place whole, since another start may be loading them
install_mod() {
  local d=$1
  mkdir -p "$d/.claude-plugin" "$d/hooks"
  echo '{"name":"remote-session-status","version":"1.0.0","description":"Writes the session state to the file RS_STATUS names"}' > "$d/.claude-plugin/plugin.json.$$"
  mv -f "$d/.claude-plugin/plugin.json.$$" "$d/.claude-plugin/plugin.json"
  echo '{"modules":["./register.js"]}' > "$d/hooks/hooks.json.$$"; mv -f "$d/hooks/hooks.json.$$" "$d/hooks/hooks.json"
  cat > "$d/hooks/register.js.$$" <<'MOD'
// remote-session's status mod. It observes: every hook passes its event on unchanged, and a failure here is swallowed.
// With RS_STATUS unset it does nothing. permission comes from classic.PermissionRequest, which fires only with a dialog up.
let file, pid, ready
let chain = Promise.resolve()
const s = {
  base: 'idle', turn: '', since: 0, progress: 0, tool: '', open: 0, aborted: '', session_id: '', version: '', model: '',
  gen: 1, started: 0, prompts: 0, reason: '', seq: 0, shown: '', published: false,
}
const waiting = new Map() // loop -> the tool whose dialog is up
const running = new Map() // "loop tool" -> open calls
const now = () => Math.floor(Date.now() / 1000)
const loop = id => id || 'main'

async function load($) {
  file = await $.env.get('RS_STATUS')
  if (!file) return false
  // $PPID of a shell the mod spawns is the claude process: a hooks module has no `process`
  pid = (await $.process.run(['sh', '-c', 'echo $PPID'])).stdout.trim()
  s.session_id = await $.session.id()
  s.started = now()
  const old = {}
  if (await $.fs.exists(file)) {
    for (const line of String(await $.fs.read(file)).split('\n')) {
      const at = line.indexOf('=')
      if (at > 0) old[line.slice(0, at)] = line.slice(at + 1)
    }
    s.gen = (Number(old.gen) || 0) + 1
    // the same process and conversation: the module was loaded again (/reload-plugins), so the counts go on
    if (old.pid === pid && old.session_id === s.session_id) {
      s.prompts = Number(old.prompts) || 0
      s.seq = Number(old.seq) || 0
      if (old.state === 'busy') s.base = 'busy'
    }
  }
  return true
}
function init($) {
  if (!ready) ready = load($).catch(() => ((ready = undefined), false))
  return ready
}
async function write($) {
  const state = s.base !== 'ended' && waiting.size ? 'permission' : s.base
  if (state !== s.shown) {
    s.shown = state
    s.since = now()
  }
  s.seq += 1
  const fields = {
    state, turn: s.turn, since: s.since, progress: s.progress, tool: s.tool, open_tools: s.open, aborted: s.aborted,
    session_id: s.session_id, pid, version: s.version, model: s.model, gen: s.gen, started: s.started, written: now(),
    prompts: s.prompts, reason: s.reason, permission_source: state === 'permission' ? 'screen' : '', seq: s.seq, end: s.seq,
  }
  const text = Object.entries(fields).map(([k, v]) => `${k}=${String(v).replace(/\s+/g, ' ')}\n`).join('')
  // $.fs.write is not atomic: written beside, then renamed over
  await $.fs.write(`${file}.tmp`, text)
  // a hung mv would hold the chain, and with it every later hook
  await $.process.run(['mv', '-f', `${file}.tmp`, file], { timeoutMs: 3000 })
  s.published = true
}
// publish: apply a change and write the snapshot; one write at a time
// debt: each event waits for its write and one mv, three per tool call and model request; ceiling: that delay on every
// step. Upgrade: publish without waiting where order allows, or an atomic write from the mods API when it has one
async function publish($, change) {
  try {
    if (!(await init($))) return
    change()
    chain = chain.then(() => write($)).catch(() => {})
    await chain
  } catch {}
}

export function register(on) {
  on('session.start', async ($, e, next) => {
    const result = await next(e)
    try {
      if (await init($)) {
        const version = (await $.session.version()).version
        const model = await $.session.model()
        await publish($, () => Object.assign(s, { version, model }))
      }
    } catch {}
    return result
  })
  // The settings hook's SessionStart event: also after /clear, which raises no session.start, and after a compaction.
  // The events journal restarts its prompt count on the same event.
  on('classic.SessionStart', async ($, e, next) => {
    const result = await next(e)
    await publish($, () => {
      s.prompts = 0
      if (e.session_id) s.session_id = e.session_id
      if (e.source === 'compact') return
      if (s.published) s.gen += 1
      Object.assign(s, { base: 'idle', started: now(), aborted: '', reason: '', turn: '', tool: '', open: 0 })
      waiting.clear()
      running.clear()
    })
    return result
  })
  // The same event the journal's UserPromptSubmit lines record, so the two counts match
  on('classic.UserPromptSubmit', async ($, e, next) => {
    const result = await next(e)
    await publish($, () => {
      s.prompts += 1
      s.aborted = ''
      if (result?.decision !== 'block') s.base = 'busy'
    })
    return result
  })
  on('classic.PermissionRequest', async ($, e, next) => {
    const result = await next(e)
    // a question put to the person is busy, as the events read it
    if (e.tool_name !== 'AskUserQuestion') await publish($, () => waiting.set(loop(e.agent_id), e.tool_name))
    return result
  })
  // the journal logs Permission here, seconds after the dialog; writing again keeps the file as new as that line
  on('classic.Notification', async ($, e, next) => {
    const result = await next(e)
    if (e.notification_type === 'permission_prompt') await publish($, () => {})
    return result
  })
  on('turn.start', async ($, e, next) => {
    if (!e.agentId) await publish($, () => Object.assign(s, { base: 'busy', turn: e.turnId, aborted: '' }))
    return next(e)
  })
  on('turn.step', async function* ($, e, next) {
    // a new model request: whatever this loop waited on is answered
    await publish($, () => {
      waiting.delete(loop(e.agentId))
      if (!e.agentId) s.progress = now()
    })
    return yield* next(e)
  })
  on('tool.call', async ($, e, next) => {
    const key = `${loop(e.agentId)} ${e.tool}`
    await publish($, () => {
      running.set(key, (running.get(key) || 0) + 1)
      s.open += 1
      if (!e.agentId) Object.assign(s, { tool: e.tool, progress: now() })
    })
    try {
      return await next(e)
    } finally {
      await publish($, () => {
        const left = Math.max(0, (running.get(key) || 0) - 1)
        running.set(key, left)
        s.open = Math.max(0, s.open - 1)
        // with another call of this tool still open the dialog may be its own: stay, and the reader asks the screen
        if (!left && waiting.get(loop(e.agentId)) === e.tool) waiting.delete(loop(e.agentId))
        if (!e.agentId) s.progress = now()
      })
    }
  })
  on('turn.complete', async ($, e, next) => {
    await publish($, () => {
      waiting.delete(loop(e.agentId))
      if (!e.agentId) Object.assign(s, { base: 'idle', aborted: e.isAborted ? 'true' : '' })
    })
    return next(e)
  })
  on('session.end', async ($, e, next) => {
    await publish($, () => {
      waiting.clear()
      Object.assign(s, { base: 'ended', reason: e.reason })
    })
    return next(e)
  })
}
MOD
  mv -f "$d/hooks/register.js.$$" "$d/hooks/register.js"
}
