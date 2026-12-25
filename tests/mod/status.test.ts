// status.test.ts: the status mod's bookkeeping, run by `claude plugin test` (tests/integration-status-mod.sh copies it beside
// the register.js the host writes). Each test fires the events a session raises and reads the status file the mod published.
// The files live in `files`: $.fs.write and the `mv` that publishes a snapshot are answered from it.
import { expect, test, mock } from 'claude-code/testing'

const FILE = '/s/x.status'

function world(on, files = {}, env = { RS_STATUS: FILE }) {
  const writes = []
  const limits = [] // each mv's timeoutMs
  mock.env(on, env)
  on('fs.exists', (_, e) => ({ value: e.path in files }))
  on('fs.read', (_, e) => ({ value: files[e.path] }))
  on('fs.write', (_, e) => {
    writes.push(e.path)
    files[e.path] = e.text
    return { value: undefined }
  })
  on('process.run', (_, e) => {
    if (e.argv[0] === 'mv') {
      limits.push(e.init?.timeoutMs)
      const [from, to] = e.argv.slice(-2)
      files[to] = files[from]
      delete files[from]
    }
    const stdout = e.argv[0] === 'sh' ? '4242\n' : ''
    return { value: { exitCode: 0, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('session.id', () => ({ value: 'sid-1' }))
  on('session.model', () => ({ value: 'claude-test-1' }))
  on('session.version', () => ({ value: { version: '2.1.332', base: '2.1.332' } }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('session.end', (_, e) => ({ sessionId: e.sessionId }))
  // the kit refuses a stub whose answer is not the event's own result shape
  on('turn.start', (_, e) => ({ turnId: e.turnId }))
  on('turn.complete', () => ({ text: '' }))
  let hold = Promise.resolve() // holdStep(): the next turn.step stays in flight until its release is called
  let entered = () => {} // ... and `entered` says the step has reached the model, past every hook above it
  on('turn.step', async function* (_, e) {
    entered()
    await hold
    return { turnId: e.turnId, index: e.index, answer: '', toolUses: [] }
  })
  on('classic.SessionStart', () => ({}))
  on('classic.UserPromptSubmit', () => ({}))
  on('classic.PermissionRequest', () => ({}))
  on('classic.Notification', () => ({}))
  const read = () => {
    const out = {}
    for (const line of (files[FILE] ?? '').split('\n')) {
      const at = line.indexOf('=')
      if (at > 0) out[line.slice(0, at)] = line.slice(at + 1)
    }
    return out
  }
  const holdStep = () => {
    let release
    hold = new Promise(r => (release = r))
    const reached = new Promise(r => (entered = r))
    return { release, reached }
  }
  return { files, writes, limits, read, holdStep }
}

async function begin($) {
  await $.classic.SessionStart({ source: 'startup', session_id: 'sid-1' })
  await $.session.start({ cwd: '/w', surface: 'terminal', isInteractive: true })
}
const prompt = $ => $.classic.UserPromptSubmit({ prompt: 'go' })
const done = ($, more = {}) => $.turn.complete({ turnId: 't1', answer: '', durationMs: 1, isAborted: false, ...more })
async function step($, more = {}) {
  for await (const _ of $.turn.step({ turnId: 't1', index: 0, model: 'm', messageCount: 1, ...more })) {
  }
}

test('without RS_STATUS the mod writes nothing', async ($, on) => {
  const w = world(on, {}, {})
  await begin($)
  await prompt($)
  await done($)
  expect(w.writes).toEqual([])
})

test('a new session is idle, and every snapshot is whole and published by rename', async ($, on) => {
  const w = world(on)
  await begin($)
  const s = w.read()
  expect(s.state).toBe('idle')
  expect(s.session_id).toBe('sid-1')
  expect(s.pid).toBe('4242')
  expect(w.limits[0]).toBe(3000) // a hung mv can't hold the hooks
  expect(s.version).toBe('2.1.332')
  expect(s.model).toBe('claude-test-1')
  expect(s.gen).toBe('1')
  expect(s.prompts).toBe('0')
  expect(s.end).toBe(s.seq)
  expect(w.files[FILE].endsWith(`end=${s.seq}\n`)).toBe(true)
  expect(Object.keys(s).join(' ')).toBe(
    'state turn since progress tool open_tools aborted session_id pid version model gen started written prompts reason permission_source usage_5h usage_5h_reset usage_7d usage_7d_reset usage_at seq end',
  )
  expect(w.writes.every(p => p === `${FILE}.tmp`)).toBe(true)
})

test('a prompt, a turn and a tool: busy, counted, and the open call closed', async ($, on) => {
  const w = world(on)
  let during
  on('tool.call', () => {
    during = w.read()
    return { result: 'ok' }
  })
  await begin($)
  const before = Number(w.read().seq)
  await prompt($)
  expect(w.read().state).toBe('busy')
  expect(w.read().prompts).toBe('1')
  await $.turn.start({ text: 'go', turnId: 't1' })
  expect(w.read().turn).toBe('t1')
  await $.tool.call({ tool: 'Bash', command: 'ls' })
  expect(during.tool).toBe('Bash')
  expect(during.open_tools).toBe('1')
  expect(during.state).toBe('busy')
  expect(w.read().open_tools).toBe('0')
  expect(Number(w.read().progress)).toBeGreaterThan(0)
  expect(Number(w.read().seq)).toBeGreaterThan(before)
})

test('a permission dialog: permission while it is up, busy once the call resolves', async ($, on) => {
  const w = world(on)
  let during
  on('tool.call', async () => {
    await $.classic.PermissionRequest({ tool_name: 'Bash', tool_input: {} })
    during = w.read()
    return { result: 'ok' }
  })
  await begin($)
  await prompt($)
  await $.tool.call({ tool: 'Bash', command: 'touch x' })
  expect(during.state).toBe('permission')
  expect(during.permission_source).toBe('screen')
  expect(w.read().state).toBe('busy')
  expect(w.read().permission_source).toBe('')
})

test('a denied call clears permission and leaves no open call', async ($, on) => {
  const w = world(on)
  on('tool.call', async () => {
    await $.classic.PermissionRequest({ tool_name: 'Bash', tool_input: {} })
    expect(w.read().state).toBe('permission')
    return { deny: 'no' }
  })
  await begin($)
  await prompt($)
  await $.tool.call({ tool: 'Bash', command: 'touch x' })
  expect(w.read().state).toBe('busy')
  expect(w.read().open_tools).toBe('0')
})

test('a turn that ends while a dialog is still recorded ends it too', async ($, on) => {
  const w = world(on)
  await begin($)
  await prompt($)
  await $.classic.PermissionRequest({ tool_name: 'Bash', tool_input: {} })
  expect(w.read().state).toBe('permission')
  await done($)
  expect(w.read().state).toBe('idle')
})

test('the next model request clears permission', async ($, on) => {
  const w = world(on)
  await begin($)
  await prompt($)
  await $.classic.PermissionRequest({ tool_name: 'Bash', tool_input: {} })
  await step($)
  expect(w.read().state).toBe('busy')
})

test('ask without a dialog (auto mode) stays busy, and so does a question put to the person', async ($, on) => {
  const w = world(on)
  const seen = []
  on('tool.call', async (_, e) => {
    if (e.tool === 'AskUserQuestion') await $.classic.PermissionRequest({ tool_name: 'AskUserQuestion', tool_input: {} })
    seen.push(w.read().state)
    return { result: 'ok' }
  })
  await begin($)
  await prompt($)
  await $.tool.call({ tool: 'Bash', command: 'touch x' })
  await $.tool.call({ tool: 'AskUserQuestion', questions: [] })
  expect(seen).toEqual(['busy', 'busy'])
})

test('an aborted turn is idle with aborted=true; the next prompt clears it', async ($, on) => {
  const w = world(on)
  await begin($)
  await prompt($)
  await done($, { isAborted: true })
  expect(w.read().state).toBe('idle')
  expect(w.read().aborted).toBe('true')
  await prompt($)
  expect(w.read().state).toBe('busy')
  expect(w.read().aborted).toBe('')
  expect(w.read().prompts).toBe('2')
})

test('a subagent turn changes neither the state nor the turn', async ($, on) => {
  const w = world(on)
  await begin($)
  await prompt($)
  await $.turn.start({ text: 'go', turnId: 't1' })
  await $.turn.start({ text: 'sub', turnId: 't2', agentId: 'a1' })
  await done($, { turnId: 't2', agentId: 'a1' })
  expect(w.read().state).toBe('busy')
  expect(w.read().turn).toBe('t1')
})

test('/clear: ended with its reason, then a new generation under the new id', async ($, on) => {
  const w = world(on)
  await begin($)
  await prompt($)
  await done($)
  await $.session.end({ reason: 'clear', sessionId: 'sid-1', resume: { id: 'sid-1' } })
  expect(w.read().state).toBe('ended')
  expect(w.read().reason).toBe('clear')
  await $.classic.SessionStart({ source: 'clear', session_id: 'sid-2' })
  const s = w.read()
  expect(s.state).toBe('idle')
  expect(s.reason).toBe('')
  expect(s.session_id).toBe('sid-2')
  expect(s.gen).toBe('2')
  expect(s.prompts).toBe('0')
})

test('a compaction restarts the prompt count and leaves a running turn busy', async ($, on) => {
  const w = world(on)
  await begin($)
  await prompt($)
  await $.classic.SessionStart({ source: 'compact', session_id: 'sid-1' })
  expect(w.read().state).toBe('busy')
  expect(w.read().prompts).toBe('0')
})

const snapshot = pid => `state=idle\ngen=4\nstarted=1\nprompts=3\npid=${pid}\nsession_id=sid-1\nseq=9\nend=9\n`

test('a reload of the mod carries the prompt count over from this process file', async ($, on) => {
  const w = world(on, { [FILE]: snapshot('4242') })
  await $.session.start({ cwd: '/w', surface: 'terminal', isInteractive: true })
  expect(w.read().prompts).toBe('3')
  expect(w.read().gen).toBe('5')
  expect(Number(w.read().seq)).toBeGreaterThan(9)
})

test('another process file lends only its generation', async ($, on) => {
  const other = `${snapshot('111').replace('seq=9\nend=9\n', '')}usage_5h=77\nusage_5h_reset=1782338400\nusage_7d=88\nusage_7d_reset=1782752400\nusage_at=1782330000\nseq=9\nend=9\n`
  const w = world(on, { [FILE]: other })
  await begin($)
  for (const k of USAGE_KEYS) expect(w.read()[k]).toBe('') // another process's reading is not ours
  expect(w.read().prompts).toBe('0')
  expect(w.read().pid).toBe('4242')
  expect(Number(w.read().gen)).toBeGreaterThan(4)
})

test('a permission notification publishes the snapshot again', async ($, on) => {
  const w = world(on)
  await begin($)
  await prompt($)
  await $.classic.PermissionRequest({ tool_name: 'Bash', tool_input: {} })
  const seq = Number(w.read().seq)
  await $.classic.Notification({ notification_type: 'permission_prompt', message: 'm' })
  expect(Number(w.read().seq)).toBeGreaterThan(seq)
  expect(w.read().state).toBe('permission')
})

// ---- usage: the plan's limits, recorded from session.measure (rs-usage-command) ----
// A reading counts only after a model response (a turn.step that returned): the flag starts false, so a first measure after a
// start or a reload changes nothing. A window is { kind, percentUsed, resetsAt? }; five_hour and seven_day are the two we keep.
const USAGE_KEYS = ['usage_5h', 'usage_5h_reset', 'usage_7d', 'usage_7d_reset', 'usage_at']
const five = (percentUsed, resetsAt) => ({ kind: 'five_hour', percentUsed, ...(resetsAt ? { resetsAt } : {}) })
const seven = (percentUsed, resetsAt) => ({ kind: 'seven_day', percentUsed, ...(resetsAt ? { resetsAt } : {}) })
const R5 = '2026-12-24T22:00:00.000Z'
const R7 = '2026-12-28T17:00:00.000Z'
const epoch = iso => String(Math.floor(Date.parse(iso) / 1000))
const measure = ($, rateLimits) => $.session.measure({ turnId: 't1', changed: [], rateLimits })
function withMeasure(on) {
  on('session.measure', (_, e) => ({ changed: e.changed }))
}
// a model response that has returned: the flag the measure hook acts on
const responded = async $ => {
  await step($)
}

test('usage: the five keys sit before seq and end, empty until a reading', async ($, on) => {
  const w = world(on)
  withMeasure(on)
  await begin($)
  const keys = Object.keys(w.read())
  expect(keys.join(' ')).toBe(
    'state turn since progress tool open_tools aborted session_id pid version model gen started written prompts reason permission_source usage_5h usage_5h_reset usage_7d usage_7d_reset usage_at seq end',
  )
  for (const k of USAGE_KEYS) expect(w.read()[k]).toBe('')
})

test('usage: both windows after a response are copied with their reset in epoch seconds and the time', async ($, on) => {
  const w = world(on)
  withMeasure(on)
  await begin($)
  await prompt($)
  await responded($)
  const before = w.read()
  await measure($, [five(23.5, R5), seven(41, R7), { kind: 'spend_limit', percentUsed: 9 }])
  const s = w.read()
  expect(s.usage_5h).toBe('23.5')
  expect(s.usage_5h_reset).toBe(epoch(R5))
  expect(s.usage_7d).toBe('41')
  expect(s.usage_7d_reset).toBe(epoch(R7))
  expect(Number(s.usage_at)).toBeGreaterThan(0)
  // nothing else's meaning changes: the state, the turn and the counts stay as they were
  for (const k of ['state', 'turn', 'since', 'progress', 'tool', 'open_tools', 'aborted', 'session_id', 'pid', 'gen', 'started', 'prompts', 'reason'])
    expect(s[k]).toBe(before[k])
  expect(s.end).toBe(s.seq)
})

test('usage: one window reported leaves the other empty; a reset that does not parse gives an empty key, never NaN', async ($, on) => {
  const w = world(on)
  withMeasure(on)
  await begin($)
  await responded($)
  await measure($, [seven(7, 'not a date')])
  const s = w.read()
  expect(s.usage_5h).toBe('')
  expect(s.usage_5h_reset).toBe('')
  expect(s.usage_7d).toBe('7')
  expect(s.usage_7d_reset).toBe('')
  expect(Object.values(s).some(v => v.includes('NaN'))).toBe(false)
  expect(Number(s.usage_at)).toBeGreaterThan(0)
})

test('usage: no window reported keeps the last reading and its time, and publishes nothing', async ($, on) => {
  const w = world(on)
  withMeasure(on)
  await begin($)
  await responded($)
  await measure($, [five(10, R5), seven(20, R7)])
  expect(w.read().usage_5h).toBe('10')
  expect(w.read().usage_7d).toBe('20')
  const kept = w.read()
  for (const none of [[], [{ kind: 'spend_limit', percentUsed: 5 }]]) {
    await responded($)
    const n = w.writes.length // taken right before the measure
    await measure($, none)
    expect(w.writes.length).toBe(n)
  }
  const s = w.read()
  expect(s.usage_5h).toBe('10')
  expect(s.usage_5h_reset).toBe(epoch(R5))
  expect(s.usage_7d).toBe('20')
  expect(s.usage_7d_reset).toBe(epoch(R7))
  expect(s.usage_at).toBe(kept.usage_at)
})

test('usage: a measure fired while the model response is still in flight changes nothing', async ($, on) => {
  const w = world(on)
  withMeasure(on)
  await begin($)
  const { release, reached } = w.holdStep()
  const inflight = step($) // the response has not returned
  await reached // the step is at the model, so the mod's own hook has run
  await measure($, [five(50, R5)])
  expect(w.read().usage_5h).toBe('')
  release()
  await inflight
  await measure($, [five(51, R5)])
  expect(w.read().usage_5h).toBe('51')
})

test('usage: a window whose percentUsed is not a number is not a reading, and the last reading stands', async ($, on) => {
  const w = world(on)
  withMeasure(on)
  await begin($)
  await responded($)
  await measure($, [five(10, R5), seven(20, R7)])
  const kept = w.read()
  expect(kept.usage_5h).toBe('10')
  for (const bad of [null, 'x', -1, undefined]) {
    await responded($)
    const n = w.writes.length // right before the measure
    await measure($, [{ kind: 'five_hour', percentUsed: bad, resetsAt: R5 }, { kind: 'seven_day', percentUsed: bad }])
    expect(w.writes.length).toBe(n)
    for (const k of USAGE_KEYS) expect(w.read()[k]).toBe(kept[k])
  }
  await responded($)
  await measure($, [{ kind: 'five_hour', percentUsed: null }, seven(25, R7)]) // one good window is a reading; the other is empty
  expect(w.read().usage_5h).toBe('')
  expect(w.read().usage_7d).toBe('25')
})

test('usage: a measure with no response since the last one changes nothing and writes nothing', async ($, on) => {
  const w = world(on)
  withMeasure(on)
  await begin($)
  await measure($, [five(1, R5)]) // no response yet: the flag starts false
  const n = w.writes.length
  expect(w.read().usage_5h).toBe('')
  await responded($)
  await measure($, [five(2, R5)])
  expect(w.read().usage_5h).toBe('2')
  const m = w.writes.length
  await measure($, [five(3, R5)]) // the flag was cleared by the stamp above
  expect(w.writes.length).toBe(m)
  expect(w.read().usage_5h).toBe('2')
  expect(n).toBeGreaterThan(0)
})

test('usage: unchanged figures after a new response are a fresh reading with a newer time', async ($, on) => {
  const old = `${snapshot('4242').replace('seq=9\nend=9\n', '')}usage_5h=10\nusage_5h_reset=${epoch(R5)}\nusage_7d=20\nusage_7d_reset=${epoch(R7)}\nusage_at=1782330000\nseq=9\nend=9\n`
  const w = world(on, { [FILE]: old })
  withMeasure(on)
  await $.session.start({ cwd: '/w', surface: 'terminal', isInteractive: true })
  expect(w.read().usage_at).toBe('1782330000')
  await responded($)
  await measure($, [five(10, R5), seven(20, R7)]) // the same figures, and e.changed holds no rateLimits: still a reading
  expect(w.read().usage_5h).toBe('10')
  expect(Number(w.read().usage_at)).toBeGreaterThan(1782330000)
})

test('usage: a subagent step counts as a response', async ($, on) => {
  const w = world(on)
  withMeasure(on)
  await begin($)
  await step($, { agentId: 'a1' })
  await measure($, [five(4, R5)])
  expect(w.read().usage_5h).toBe('4')
})

test('usage: a reload in the same process and conversation keeps the reading and its time; the flag starts false', async ($, on) => {
  const old = `${snapshot('4242').replace('seq=9\nend=9\n', '')}usage_5h=30\nusage_5h_reset=1782338400\nusage_7d=50\nusage_7d_reset=1782752400\nusage_at=1782330000\nseq=9\nend=9\n`
  const w = world(on, { [FILE]: old })
  withMeasure(on)
  await $.session.start({ cwd: '/w', surface: 'terminal', isInteractive: true })
  const s = w.read()
  expect(s.usage_5h).toBe('30')
  expect(s.usage_5h_reset).toBe('1782338400')
  expect(s.usage_7d).toBe('50')
  expect(s.usage_7d_reset).toBe('1782752400')
  expect(s.usage_at).toBe('1782330000')
  await measure($, [five(99, R5)]) // no response since the reload: not stamped as new
  expect(w.read().usage_5h).toBe('30')
  expect(w.read().usage_at).toBe('1782330000')
})

test('usage: the reading survives /clear, under the new id', async ($, on) => {
  const w = world(on)
  withMeasure(on)
  await begin($)
  await responded($)
  await measure($, [five(30, R5), seven(50, R7)])
  const at = w.read().usage_at
  await $.session.end({ reason: 'clear', sessionId: 'sid-1', resume: { id: 'sid-1' } })
  await $.classic.SessionStart({ source: 'clear', session_id: 'sid-2' })
  const s = w.read()
  expect(s.session_id).toBe('sid-2')
  expect(s.usage_5h).toBe('30')
  expect(s.usage_5h_reset).toBe(epoch(R5))
  expect(s.usage_7d).toBe('50')
  expect(s.usage_7d_reset).toBe(epoch(R7))
  expect(s.usage_at).toBe(at)
})
