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
  on('turn.step', async function* (_, e) {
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
  return { files, writes, limits, read }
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
    'state turn since progress tool open_tools aborted session_id pid version model gen started written prompts reason permission_source seq end',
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
  const w = world(on, { [FILE]: snapshot('111') })
  await begin($)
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
