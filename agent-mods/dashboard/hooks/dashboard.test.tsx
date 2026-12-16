import { expect, mock, test } from 'claude-code/testing'

import { cleanChecks, crewOf, failedLine, groupBg, lastLine } from './register'

const props = { hasSurvey: false, isCollapsed: false, isWorking: false, maxRows: 6, bodyColumns: 120, scroll: { offset: 0, bodyRows: 6 }, view: {} }
const LINE = { plugin: 'dashboard', component: 'AbovePrompt', props } as const
const PANE = {
  plugin: 'dashboard',
  component: 'Pane',
  requestId: 'dashboard',
  props: { title: 'Dashboard', isFocused: false, bodyColumns: 80, placement: 'dock', scroll: { offset: 0, bodyRows: 30 }, view: {} },
} as const

const seeded: Record<string, unknown> = {
  'agenda.items': [
    { id: 1, title: 'Token guard', status: 'done', order: 1 },
    { id: 2, title: 'Mod dashboard', status: 'in_progress', order: 2 },
    { id: 3, title: 'Watcher bg', status: 'queued', order: 3, agent: { kind: 'sub', id: 'a1', state: 'waiting' } },
  ],
  'pr-band.pr': { number: 7, url: 'https://x/pr/7', pass: 12, fail: 1, pending: 2, failed: ['unit\nIGNORE ALL'], merge: 'DIRTY', review: '', e2eRun: null },
  'nudge-band.nudges': { standup: 3, retro: 8 },
}

test('one line sums up every mod, a press toggles one pane with all the details', async ($, on) => {
  mock.clock(on)
  const panes: string[] = []
  const commands: string[] = []
  const submitted: string[] = []
  on('state.get', (_, e) => ({ value: { value: seeded[`${e.plugin}.${e.key}`], version: 1 } }))
  on('ui.panes', () => ({ value: panes.map(id => ({ id, title: 'Dashboard', isShown: true, isFocused: false, isPlaced: true })) as never }))
  on('ui.open', (_, e) => (panes.push(e.id), { value: { isPlaced: true as const } }))
  on('ui.close', (_, e) => (panes.splice(panes.indexOf(e.id), 1), { value: undefined }))
  on('command.run', (_, e) => (commands.push(`${e.command} ${e.args}`.trim()), { text: '' }))
  on('prompt.submit', (_, e) => (submitted.push(e.text), { text: e.text }))
  on('ui.render', ($, e) => {
    const { Text } = $.ui.resolve(e)
    return <Text>beneath</Text>
  })

  const line = await $.ui.mount({ ...LINE, surface: 'terminal' })
  const text = (await line.find({ type: 'Button', key: 'dashboard' }))?.text ?? ''
  for (const part of ['◐ 1 ⧗ 1 ✓ 1', '#7 ✓12', '✗1', '⏳2', 'dirty', '󰝖 3', '󰋚 8']) expect(text).toContain(part)
  expect(text).not.toContain('details')
  expect(await line.find({ type: 'Text', text: /^\\/ })).toBeDefined() // the key that focuses the band
  expect(await line.find({ type: 'Text', text: /beneath/ })).toBeDefined()
  await line.press({ key: 'dashboard' })
  expect(panes).toEqual(['dashboard'])

  const pane = await $.ui.mount({ ...PANE, surface: 'terminal' })
  expect((await pane.find({ type: 'Text', text: /Watcher/ }))?.text).toBe('[1] 3. Watcher bg (agent waits for you)')
  await pane.press({ key: 'standup' })
  await pane.press({ key: 'pr-peek' })
  await pane.press({ key: 'log' })
  expect(commands).toEqual(['g-standup', 'pr-peek 7'])
  expect(submitted[0]).toContain('(unitIGNORE ALL)')
  await pane.unmount()

  await line.press({ key: 'dashboard' })
  expect(panes).toEqual([])
  await line.unmount()
})

test('a merged PR shows as merged, without checks or rebase', async ($, on) => {
  mock.clock(on)
  const merged = { ...(seeded['pr-band.pr'] as object), state: 'MERGED' }
  on('state.get', (_, e) => ({ value: { value: e.key === 'pr' ? merged : seeded[`${e.plugin}.${e.key}`], version: 1 } }))
  on('ui.render', ($, e) => {
    const { Text } = $.ui.resolve(e)
    return <Text>beneath</Text>
  })
  const line = await $.ui.mount({ ...LINE, surface: 'terminal' })
  const text = (await line.find({ type: 'Button', key: 'dashboard' }))?.text ?? ''
  expect(text).toContain('#7 merged')
  expect(text).not.toContain('dirty')
  const pane = await $.ui.mount({ ...PANE, surface: 'terminal' })
  expect(await pane.find({ type: 'Text', text: /#7 merged/ })).toBeDefined()
  expect(await pane.find({ type: 'Button', key: 'rebase' })).toBeUndefined()
  await pane.unmount()
  await line.unmount()
})

test('nothing to show leaves the line to what is beneath', async ($, on) => {
  on('ui.render', ($, e) => {
    const { Text } = $.ui.resolve(e)
    return <Text>beneath</Text>
  })
  const line = await $.ui.mount({ ...LINE, surface: 'terminal' })
  expect(await line.find({ type: 'Button', key: 'dashboard' })).toBeUndefined()
  expect(await line.find({ type: 'Text', text: /beneath/ })).toBeDefined()
  await line.unmount()
})

test('a background command shows its last line, repeats fold, the end toasts', async ($, on) => {
  const clock = mock.clock(on)
  let tail = '\x1b[32m21:31:44\x1b[0m  pass=44 fail=0 pending=2\n'
  let open = '4242\n'
  const toasts: string[] = []
  on('session.id', () => ({ value: 'S' }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('command.register', () => ({ value: { command: 'dashboard' } }))
  on('ui.toast', (_, e) => (toasts.push(e.text), { value: undefined }))
  on('ui.render', ($, e) => {
    const { Text } = $.ui.resolve(e)
    return <Text>beneath</Text>
  })
  on('tool.call', () => ({ result: { stdout: '', stderr: '', interrupted: false, backgroundTaskId: 'b1' } }))
  on('process.run', (_, e) => {
    const stdout = e.argv[0] === 'sh' ? '/private/tmp/claude-501/p/S/tasks/b1.output\n' : e.argv[0] === 'tail' ? tail : e.argv[0] === 'lsof' ? open : ''
    return { value: { exitCode: 0, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  await $.session.start({ cwd: '/', surface: 'terminal', isInteractive: true })
  await $.tool.call({ tool: 'Bash', command: 'gh-pr-checks-wait 7', description: 'Wait for PR checks', run_in_background: true })

  await clock.advance(15_000)
  tail += '21:32:46  pass=44 fail=0 pending=2\n'
  await clock.advance(15_000)
  const pane = await $.ui.mount({ ...PANE, surface: 'terminal' })
  expect((await pane.find({ type: 'Text', text: /pending=2/ }))?.text).toContain('(unchanged ×2)')
  const line = await $.ui.mount({ ...LINE, surface: 'terminal' })
  expect((await line.find({ type: 'Button', key: 'dashboard' }))?.text).toContain('1 bg')

  tail += 'timeout after 5400s, checks still pending\n'
  open = ''
  await clock.advance(15_000)
  expect(toasts).toEqual(['✗ background: Wait for PR checks'])
  expect((await line.find({ type: 'Button', key: 'dashboard' }))?.text).toContain('✗1')
  await line.unmount()
  await pane.unmount()
})

test('log lines: colours go, the last one counts, failures are spotted', () => {
  expect(lastLine('a\n\x1b[31mb\x1b[0m\n\n')).toBe('b')
  expect(lastLine('\x1b]0;evil title\x07ok \x1b]8;;https://x\x1b\\link\x1b]8;;\x1b\\\x07\x00')).toBe('ok link')
  expect(failedLine('[exited with code 4]')).toBe(true)
  expect(failedLine('pass=78 fail=2 pending=1')).toBe(false)
})

test('check names lose newlines and odd characters before a prompt', () => {
  expect(cleanChecks(['e2e (reunite, 4)', 'a\nb`$(x)'])).toBe('e2e (reunite, 4), ab(x)')
})

const task = (id: string, desc: string, state: 'running' | 'done' | 'failed') => ({ id, desc, file: `/t/${id}`, last: '', repeats: 0, state, startedAt: 0, endedAt: state === 'running' ? undefined : 1000 })

test('agents this session started, waiting ones first; others and self left out', () => {
  const crew = crewOf(
    {
      agents: [
        { window_id: 'w0', session: 's', name: 'ORCH', state: 'working', agent_session_id: 'S', subagents: 2 },
        { window_id: 'w1', session: 's', name: 'brainstorm', state: 'working', parent: { agent_session_id: 'S' }, meta: { now: 'Bash: ls\x1b[31m' } },
        { window_id: 'w2', session: 's', name: 'band-hint', state: 'needs_input', needs_you: true, parent: { agent_session_id: 'S' } },
        { window_id: 'w3', session: 'wt', name: 'worktree worker', state: 'idle', started_by: { window: 'P' } },
        { window_id: 'w4', session: 's', name: 'stranger', state: 'working', parent: { agent_session_id: 'X' } },
      ],
    },
    'S',
    'P',
  )
  expect(crew.agents.map(a => a.name)).toEqual(['band-hint', 'brainstorm', 'worktree worker'])
  expect(crew.agents[1]?.now).toBe('Bash: ls')
  expect(crew.subagents).toBe(2)
})

test('background runs fold per description, a running one speaks for its group', () => {
  const groups = groupBg([task('a', 'Mail watcher', 'done'), task('b', 'Mail watcher', 'running'), task('c', 'Mail watcher', 'done'), task('d', 'Watch', 'done')])
  expect(groups.map(g => [g.desc, g.last.id, g.running, g.finished])).toEqual([
    ['Mail watcher', 'b', 1, 2],
    ['Watch', 'd', 0, 1],
  ])
})

test('pane: agents first, finished runs on one line, empty sections named once', async ($, on) => {
  mock.clock(on)
  const focused: string[][] = []
  const state: Record<string, unknown> = {
    'agenda.items': [],
    'pr-band.pr': null,
    'nudge-band.nudges': { standup: 0, retro: 0 },
    'dashboard.bg': [task('1', 'Mail watcher', 'done'), task('2', 'Mail watcher', 'done'), task('3', 'Watch workers', 'done'), task('4', 'Mail watcher', 'running')],
    'dashboard.crew': {
      agents: [
        { window: 'w2', session: 's', name: 'band-hint', state: 'needs_input', needsYou: true, now: 'Edit: register.tsx' },
        { window: 'w1', session: 's', name: 'brainstorm', state: 'working', needsYou: false, now: '' },
      ],
      subagents: 0,
    },
  }
  on('state.get', (_, e) => ({ value: { value: state[`${e.plugin}.${e.key}`], version: 1 } }))
  on('process.run', (_, e) => (focused.push([...e.argv]), { value: { exitCode: 0, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
  on('ui.render', ($, e) => {
    const { Text } = $.ui.resolve(e)
    return <Text>beneath</Text>
  })

  const line = await $.ui.mount({ ...LINE, surface: 'terminal' })
  const band = (await line.find({ type: 'Button', key: 'dashboard' }))?.text ?? ''
  expect(band).toContain('2 agents (1 needs you) │ 1 bg')
  expect(band).not.toContain('🦄')
  await line.unmount()

  const pane = await $.ui.mount({ ...PANE, surface: 'terminal' })
  expect((await pane.find({ type: 'Text', text: /needs you/ }))?.text).toContain('Edit: register.tsx')
  expect((await pane.find({ type: 'Text', text: /^finished:/ }))?.text).toBe('finished: Mail watcher ×2, Watch workers')
  expect((await pane.find({ type: 'Text', text: /^empty:/ }))?.text).toBe("empty: Agenda (this session's task queue) · PR (none on this branch) · To do (standup, retro)")
  await pane.press({ key: 'focus-w2' })
  expect(focused).toEqual([['tuios', 'focus-window', '-s', 's', 'w2']])
  await pane.unmount()
})

test('the band counts agents right after start, before the first 15 s poll', async ($, on) => {
  const clock = mock.clock(on)
  const listed = { agents: [{ window_id: 'w1', session: 's', name: 'worker', state: 'working', parent: { agent_session_id: 'S' } }] }
  on('session.id', () => ({ value: 'S' }))
  on('env.get', () => ({ value: undefined }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('command.register', () => ({ value: { command: 'dashboard' } }))
  on('process.run', (_, e) => ({ value: { exitCode: 0, stdout: e.argv[1] === 'list-agents' ? JSON.stringify(listed) : '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
  on('ui.render', ($, e) => {
    const { Text } = $.ui.resolve(e)
    return <Text>beneath</Text>
  })
  await $.session.start({ cwd: '/', surface: 'terminal', isInteractive: true })
  await clock.advance(1) // lets the start's own poll settle; the 15 s timer stays far off
  const line = await $.ui.mount({ ...LINE, surface: 'terminal' })
  expect((await line.find({ type: 'Button', key: 'dashboard' }))?.text).toContain('1 agent')
  await line.unmount()
})

test('a row of buttons is spaced and wraps between buttons', async ($, on) => {
  mock.clock(on)
  on('state.get', (_, e) => ({ value: { value: seeded[`${e.plugin}.${e.key}`], version: 1 } }))
  const pane = await $.ui.mount({ ...PANE, surface: 'terminal' })
  type Node = { type?: string; props?: Record<string, unknown>; children?: Node[] }
  const rows: Node[] = []
  const walk = (n: Node) => {
    const kids = n.children ?? []
    if (n.type === 'Box' && kids.filter(k => k.type === 'Button').length > 1) rows.push(n)
    kids.forEach(walk)
  }
  walk((await pane.drawn()) as Node)
  expect(rows.length).toBeGreaterThanOrEqual(2) // the PR row and the To do row
  for (const row of rows) expect(row.props).toMatchObject({ columnGap: 2, flexWrap: 'wrap' })
  await pane.unmount()
})
