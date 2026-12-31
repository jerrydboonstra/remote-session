# The status mod: a Claude Code mod that only sessions started here load. It writes what the session is doing to the file
# RS_STATUS names, and state_why reads it before the events and the screen. This file holds definitions only (it sorts first).
# It also holds the other thing every session carries: the hook (install_hooks) and the records reply reads (fingerprints, .asked,
# the idle check and rs_reply_cmd).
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
  local s st why
  bash -lc 'command -v tackroom' >/dev/null 2>&1 </dev/null || fail "--secret $secrets: no tackroom on $callhost's login shell PATH; nothing was started"
  st=$(bounded 60 bash -lc 'tackroom status' 2>&1 </dev/null) || true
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
// the plan's limits, the last reading and when it was taken; responded: a model response has returned since the last reading
const usage = { u5: '', r5: '', u7: '', r7: '', at: '' }
let responded = false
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
      Object.assign(usage, { u5: old.usage_5h || '', r5: old.usage_5h_reset || '', u7: old.usage_7d || '', r7: old.usage_7d_reset || '', at: old.usage_at || '' })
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
    prompts: s.prompts, reason: s.reason, permission_source: state === 'permission' ? 'screen' : '',
    usage_5h: usage.u5, usage_5h_reset: usage.r5, usage_7d: usage.u7, usage_7d_reset: usage.r7, usage_at: usage.at, seq: s.seq, end: s.seq,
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
    const r = yield* next(e)
    responded = true // subagent steps count: the limits are the account's
    return r
  })
  on('session.measure', async ($, e, next) => {
    try {
      const w = Array.isArray(e.rateLimits) ? e.rateLimits : []
      // a window counts only with a percentUsed that is itself a number of 0 or more: null, text or a negative is no reading
      const ok = x => x && typeof x.percentUsed === 'number' && Number.isFinite(x.percentUsed) && x.percentUsed >= 0
      const a = w.find(x => ok(x) && x.kind === 'five_hour'), b = w.find(x => ok(x) && x.kind === 'seven_day')
      if (responded && (a || b)) {
        const pct = x => (x ? String(x.percentUsed) : '')
        const rst = x => { const m = x && x.resetsAt ? Date.parse(x.resetsAt) : NaN; return Number.isFinite(m) ? String(Math.floor(m / 1000)) : '' }
        await publish($, () => {
          Object.assign(usage, { u5: pct(a), r5: rst(a), u7: pct(b), r7: rst(b), at: String(now()) })
          responded = false
        })
      }
    } catch {}
    return next(e)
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

# usage_read: the plan limits the status mod last recorded on this host. Walks every status file in the state folder, skips one that
# is not whole (end= equal to seq= on the last line) or whose usage_at is not a number, and takes the newest usage_at. Sets
# UR_NAME (the session), UR_AT, and UR_5 UR_5R UR_7 UR_7R (percent and reset in epoch seconds; empty when not reported); returns 1
# with no reading. It reads only the five usage keys, seq and end. The one reader besides status_state (tests/unit-status-guards.sh)
usage_read() {
  local f k v lk at seq end b="" a5 r5 a7 r7 best=-1 now
  now=$(date +%s)
  UR_NAME="" UR_AT="" UR_5="" UR_5R="" UR_7="" UR_7R=""
  # shellcheck disable=SC2034  # read by the usage command in host-3-commands.sh, which is joined to this file
  for f in "$STATE"/*.status; do
    [ -f "$f" ] || continue
    at="" seq="" end="" lk="" a5="" r5="" a7="" r7=""
    while IFS='=' read -r k v; do
      lk=$k
      case $k in usage_at) at=$v ;; seq) seq=$v ;; end) end=$v ;; usage_5h) a5=$v ;; usage_5h_reset) r5=$v ;; usage_7d) a7=$v ;; usage_7d_reset) r7=$v ;; esac
    done < "$f"
    [[ $lk = end && $seq =~ ^[0-9]+$ && $end = "$seq" && $at =~ ^[1-9][0-9]{0,11}$ && $at -le $((now + 300)) ]] || continue   # a usage_at more than 5 minutes ahead of this host is not believed
    [[ -z $a5 || $a5 =~ ^[0-9]+(\.[0-9]+)?$ ]] && [[ -z $a7 || $a7 =~ ^[0-9]+(\.[0-9]+)?$ ]] || continue
    [[ -z $r5 || $r5 =~ ^[1-9][0-9]{0,11}$ ]] && [[ -z $r7 || $r7 =~ ^[1-9][0-9]{0,11}$ ]] || continue
    [ -n "$a5$a7" ] || continue
    b=${f##*/}; b=${b%.status}
    if [ "$at" -gt "$best" ]; then best=$at; UR_NAME=$b UR_AT=$at UR_5=$a5 UR_5R=$r5 UR_7=$a7 UR_7R=$r7; fi
  done
  [ "$best" -ge 0 ]
}

# RS_FP_PY: the one fingerprint: SHA-256 of a text with line endings made newlines, the white space at its two ends trimmed, and
# exactly one wrapper removed: Claude Code gives the hook a long paste as "\n\n<pasted_content id=\"X\">\n" + text + "\n</pasted_content
# id=\"X\">\n" (same id in both tags; tests/fixtures-hooks). Any other shape is hashed as it is, so it does not match: no reply
RS_FP_PY='import hashlib, re
def fp(t):
    t = t.replace("\r\n", "\n").replace("\r", "\n")
    m = re.fullmatch(r"\n\n<pasted_content id=\"([A-Za-z0-9]+)\">\n(.*)\n</pasted_content id=\"\1\">\n", t, re.S)
    if m: t = m.group(2)
    return hashlib.sha256(t.strip().encode("utf-8")).hexdigest()'
# fp <text>: its fingerprint, from python3 (no python3, no replies)
fp() { printf %s "$1" | python3 -I -c "$RS_FP_PY"$'\nimport sys\nprint(fp(sys.stdin.buffer.read().decode("utf-8", "replace")))'; }
# asked_write <text>: the record of the last message this version sends: <name>.asked holds its fingerprint, this session's tmux id
# and start time, and the time in UTC. Written under the typing lock, after every refusal check and just before the paste, with
# the saved turn and reply removed first. With no python3 nothing is written (reply says so); a record that can't be written
# refuses the send, nothing typed
asked_write() {
  command -v python3 >/dev/null 2>&1 || return 0
  local base=${EV%.events} h id
  h=$(fp "$1") && [ -n "$h" ] || fail "couldn't fingerprint the message; nothing typed"
  id=$(tm display-message -p -t "=$S:" '#{session_id} #{session_created}' 2>/dev/null)
  rm -f "$base.turn" "$base.reply"
  ( umask 077; printf '%s\n%s\n%s\n' "$h" "$id" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$base.asked.$$" ) && mv -f "$base.asked.$$" "$base.asked" ||
    { rm -f "$base.asked.$$"; fail "couldn't record the message sent in $base.asked; nothing typed"; }
}
# reply_forget <events file>: this session's three reply records (a start empties the events file, stop ends the session)
# the records, by their names under the state folder: $STATE/$S.asked $STATE/$S.turn $STATE/$S.reply
reply_forget() { local b=${1%.events}; rm -f "$b.asked" "$b.turn" "$b.reply"; }
# RS_HOOK_PY: what the hook does with its input (after fp, from RS_FP_PY): saves the turn, and the reply for it. It holds no single quote
RS_HOOK_PY='import json, os, sys, tempfile
ev, base = sys.argv[1], sys.argv[2]
def rm(*suffixes):
    for x in suffixes:
        try: os.unlink(base + x)
        except OSError: pass
def put(suffix, text):
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(base) or ".", prefix=".reply.")
    with os.fdopen(fd, "w", encoding="utf-8") as f: f.write(text)
    os.replace(tmp, base + suffix)
try:
    d = json.load(sys.stdin)
    if not isinstance(d, dict): d = None
except Exception:
    d = None
try:
    if ev == "SessionStart":
        # a compaction keeps the turn; so does a source that cannot be read
        src = d.get("source") if d else None
        if src is not None and src != "compact": rm(".turn", ".reply")
    elif ev == "UserPromptSubmit":
        rm(".reply")
        p = d.get("prompt") if d else None
        if isinstance(p, str): put(".turn", fp(p) + "\n")
        else: rm(".turn")
    elif ev == "Stop":
        try: turn = open(base + ".turn", encoding="utf-8").readline().strip()
        except OSError: turn = ""
        m = d.get("last_assistant_message") if d else None
        if turn and isinstance(m, str) and m: put(".reply", turn + "\n" + m)
except Exception:
    pass'
# install_hooks: the hook script and a settings file naming it for every event we track. The names are this version's own
# (reply-hook.sh, reply-hooks.json): an older start rewrites only hook.sh and hooks.json, so a session started here keeps its hook
install_hooks() {
  mkdir -p "$STATE"
  {
    cat <<'HOOK'
#!/bin/bash
# remote-session hook: one line per event to $RS_EVENTS, and the saved turn and reply reply reads. Never blocks, never fails the session.
f=${RS_EVENTS:-}; ev=${1:-}; [ -n "$f" ] && [ -n "$ev" ] || exit 0
input=$(cat 2>/dev/null)
if [ "$ev" = Notification ]; then
  # only a permission prompt matters; the other notifications (idle reminders) change nothing
  grep -q '"notification_type" *: *"permission_prompt"' <<<"$input" || exit 0
  ev=Permission
fi
HOOK
    printf 'FP_PY=%q\nHOOK_PY=%q\n' "$RS_FP_PY" "$RS_HOOK_PY"
    cat <<'HOOK'
case $ev in
  UserPromptSubmit|Stop|SessionStart)
    # before the Stop line below: a caller that sees the session idle finds its reply already saved
    if command -v python3 >/dev/null 2>&1; then
      t=""; command -v timeout >/dev/null 2>&1 && t="timeout 2"
      printf '%s' "$input" | $t python3 -I -c "$FP_PY"$'\n'"$HOOK_PY" "$ev" "${f%.events}" >/dev/null 2>&1
    fi ;;
esac
echo "$(date +%s) $ev" >> "$f" 2>/dev/null
exit 0
HOOK
  } > "$STATE/reply-hook.sh.$$"
  chmod +x "$STATE/reply-hook.sh.$$"; mv -f "$STATE/reply-hook.sh.$$" "$STATE/reply-hook.sh"
  local e hooks=""
  for e in SessionStart UserPromptSubmit PreToolUse PostToolUse Notification Stop SessionEnd; do
    hooks+="${hooks:+,}\"$e\":[{\"hooks\":[{\"type\":\"command\",\"command\":\"$STATE/reply-hook.sh $e\"}]}]"
  done
  # editorMode: the account may use vim keys; a driven session gets the plain, modeless editor
  # promptSuggestionEnabled: Claude Code's dim suggested prompt in an empty box reads as typed text to a caller
  echo "{\"editorMode\":\"normal\",\"promptSuggestionEnabled\":false,\"hooks\":{$hooks}}" > "$STATE/reply-hooks.json.$$"
  mv -f "$STATE/reply-hooks.json.$$" "$STATE/reply-hooks.json"
}
# state_q: sets w (the word and its source) and st (the word), as state_why says them, with `question` where Claude asked something
# with AskUserQuestion and its dialog is up. idle_check, approve and deny read it; it changes no draft record. state() and state_why
# keep their own words
state_q() {
  local SQ
  # state_why runs in a subshell, so its SQ comes back on a last line of its own
  w=$(state_why; echo "SQ=$SQ"); SQ=${w##*$'\n'SQ=}; w=${w%$'\n'SQ=*}; st=${w%% *}
  # a question asked with AskUserQuestion, its dialog up: busy, or permission where the events read its first option as one
  if [ "$SQ" = question ] && { [ "$st" = busy ] || [ "$st" = permission ]; } && dialog_open; then st=question; fi
}
# idle_check: what idle says, drafts included: sets w (the word and its source) and st (the word). typed: idle, but the prompt box holds
# text this launcher didn't send (the owner's draft), so a paste would join it. An earlier send's own text, left by a lost Enter, is
# not a draft: the next send clears it
idle_check() {
  local pend box
  state_q
  if [ "$st" = idle ] && [ -n "$(draft_text)" ]; then
    pend=$STATE/${S#rs-}.pending
    [ -f "$pend" ] && { box=$(draft_text | tr -d '[:space:]'); [ "$box" = "$(tr -d '[:space:]' < "$pend")" ] || [[ $box == "[Pastedtext"* ]]; } || st=typed
    # a draft typed in an idle session: note when it was first seen, for clear
    [ "$st" != typed ] || draft_seen "$(draft_hash)" >/dev/null
  fi
  # anything but a draft in an idle box ends the note: a draft that was submitted must not hand its age to the next one
  # the owner types (busy included: the turn that took the draft has begun)
  [ "$st" = typed ] || draft_gone
}
# rs_reply_cmd <name>: the host half of reply. Idle's own check first (any word but idle: nothing on stdout, the word on stderr,
# idle's code). When idle, the saved reply is printed only if its fingerprint is .asked's and this session's id and start time are the
# ones .asked holds; it is looked for again for up to 2s, since the hook may still be finishing. The answer is a first line
# "rs-reply: host <time asked> <seconds ago>", then the message in base64, so the session's words can never read as anything else
rs_reply_cmd() {
  sess "$1"
  if [ -f "$CF" ]; then
    # a cloud session: the host only says where the reply is; the caller fetches it. "rs-reply: cloud <token> <n> <address>", then the page
    local crec=$STATE/$1.cloud-replies ctok cn caddr
    [ -f "$crec" ] || { echo "remote-session: $1 was started without --replies, so there is no reply to read; its page: $(cloud_url)" >&2; exit 5; }
    { IFS= read -r ctok; IFS= read -r cn; IFS= read -r caddr; } < "$crec" 2>/dev/null
    [[ $ctok =~ ^[A-Za-z0-9]+$ ]] && [[ $cn =~ ^[0-9]+$ ]] || fail "$crec is not a reply record; its page: $(cloud_url)"
    echo "rs-reply: cloud $ctok $cn $caddr"; cloud_url; exit 0
  fi
  command -v python3 >/dev/null 2>&1 || fail "this host has no python3, which reply needs to read the saved reply"
  local base=${EV%.events} end=$((SECONDS + 2)) af id want got asked_t ago
  while :; do
    idle_check "$1"
    [ "$st" = idle ] || { echo "$st" >&2; exit "$(code "$st")"; }
    # no record, or one a different session left: no reply to look for
    [ -f "$base.asked" ] || break
    { IFS= read -r af; IFS= read -r want; IFS= read -r asked_t; } < "$base.asked" 2>/dev/null
    id=$(tm display-message -p -t "=$S:" '#{session_id} #{session_created}' 2>/dev/null)
    [ "$id" = "$want" ] || break
    got=""; [ ! -f "$base.reply" ] || IFS= read -r got < "$base.reply" 2>/dev/null
    if [ -n "$got" ] && [ "$got" = "$af" ]; then
      ago=$(( $(date +%s) - $(date -u -d "$asked_t" +%s 2>/dev/null || python3 -I -c 'import sys, calendar, time; print(calendar.timegm(time.strptime(sys.argv[1], "%Y-%m-%dT%H:%M:%SZ")))' "$asked_t") )); [ "$ago" -ge 0 ] || ago=0   # a clock stepped back
      echo "rs-reply: host $asked_t $ago"; tail -n +2 "$base.reply" | base64 | tr -d '\n'; echo; exit 0
    fi
    [ "$SECONDS" -lt "$end" ] || break
    sleep 0.2
  done
  echo "remote-session: no reply to the last message sent; read the screen" >&2; exit 8
}
