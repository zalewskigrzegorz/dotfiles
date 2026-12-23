import { expect, mock, test } from 'claude-code/testing'
import type { TestBody } from 'claude-code/testing'

import { nextDigit, parseAnswer, parseDecisions, plural } from './register'
import type { Question } from '../types'

const TOOL = 'mcp__qpanel__ask' as const
const NOW = Date.parse('2026-12-10T20:00:00Z')
const DECISIONS = [
  '2026-12-09 19:00 | old | wczoraj | nie dziś',
  '2026-12-10 13:08 | tina-oven | worker Sonnet high | +3 kod | jedna usługa',
].join('\n')

let ask = 'popup'
let group = 'home\n' // what orch-group --pane prints: empty for a pane that is no orchestrator
const sent: string[] = []
async function start([$, on]: Parameters<TestBody>) {
  mock.clock(on, { now: NOW })
  const kv = new Map<string, unknown>()
  on('store.get', (_, e) => ({ value: kv.get(e.key) }))
  on('store.set', (_, e) => (kv.set(e.key, e.value), { value: undefined }))
  on('store.delete', (_, e) => (kv.delete(e.key), { value: undefined }))
  on('store.keys', () => ({ value: [...kv.keys()] }))
  on('session.id', () => ({ value: 'S' }))
  on('env.get', (_, e) => ({ value: ({ TUIOS_PANE_ID: 'p1', HOME: '/h' } as Record<string, string>)[e.name] }))
  on('tool.register', (_, e) => ({ value: { tool: `mcp__qpanel__${e.name}` } }))
  on('command.register', () => ({ value: { command: 'pytania' } }))
  on('process.run', (_, e) => {
    const out = e.argv[0] === 'greg-where' ? JSON.stringify({ ask }) : e.argv[0] === 'orch-group' ? group : DECISIONS
    return { value: { exitCode: 0, stdout: out, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('prompt.submit', (_, e) => (sent.push(e.text), { text: e.text }))
  await $.session.start({ cwd: '/', surface: 'terminal', isInteractive: true })
}
const text = (r: unknown) => (r && typeof r === 'object' && 'result' in r ? String(r.result) : JSON.stringify(r))

test('digits run 1-9 then 0 and skip open ones', () => {
  const q = (n: number, status: Question['status'] = 'open'): Question => ({ n, question: '', context: '', options: [], status, at: 0 })
  expect(nextDigit([])).toBe(1)
  expect(nextDigit([q(1), q(2)])).toBe(3)
  expect(nextDigit([q(1), q(9, 'answered')])).toBe(0)
  expect(nextDigit([q(0, 'answered'), q(1), q(2, 'answered')])).toBe(3)
  expect(nextDigit([1, 2, 3, 4, 5, 6, 7, 8, 9, 0].map(n => q(n)))).toBe(null)
})

test('only a lone leading digit is an answer', () => {
  expect(parseAnswer('3 tak')).toEqual({ n: 3, rest: 'tak' })
  expect(parseAnswer('7')).toEqual({ n: 7, rest: '' })
  expect(parseAnswer('(7) jutro')).toEqual({ n: 7, rest: 'jutro' })
  expect(parseAnswer('1Password się wiesza')).toBe(null)
  expect(parseAnswer('2026 to rok')).toBe(null)
})

test('polish plurals', () => {
  expect(plural(1, 'pytanie', 'pytania', 'pytań')).toBe('1 pytanie')
  expect(plural(2, 'pytanie', 'pytania', 'pytań')).toBe('2 pytania')
  expect(plural(5, 'pytanie', 'pytania', 'pytań')).toBe('5 pytań')
  expect(plural(12, 'pytanie', 'pytania', 'pytań')).toBe('12 pytań')
  expect(plural(22, 'pytanie', 'pytania', 'pytań')).toBe('22 pytania')
})

test('the band says loudly how many questions wait, in words, not digits', async ($, on) => {
  on('ui.render', ($, e) => {
    const { Text } = $.ui.resolve(e)
    return <Text>beneath</Text>
  })
  await start([$, on])
  await $.tool.call({ tool: TOOL, action: 'add', question: 'A?' })
  await $.tool.call({ tool: TOOL, action: 'add', question: 'B?' })
  const props = { hasSurvey: false, isCollapsed: false, isWorking: false, maxRows: 6, bodyColumns: 120, scroll: { offset: 0, bodyRows: 6 }, view: {} }
  const line = await $.ui.mount({ plugin: 'qpanel', component: 'AbovePrompt', props, surface: 'terminal' } as never)
  const text = (await line.find({ type: 'Button', key: 'qpanel' }))?.text ?? ''
  expect(text).toContain('2 PYTANIA CZEKAJĄ')
  expect(text).toContain('1 decyzja dziś')
  expect(text).not.toContain('(1)')
  expect(await line.find({ type: 'Text', text: /^\\/ })).toBeDefined() // the key that focuses the band
  expect(await line.find({ type: 'Text', text: /beneath/ })).toBeDefined()
  await line.unmount()
})

test("decisions keep today's lines and the reason with its pipes", () => {
  expect(parseDecisions(DECISIONS, '2026-12-10')).toEqual([
    { time: '13:08', slug: 'tina-oven', decision: 'worker Sonnet high', reason: '+3 kod | jedna usługa' },
  ])
})

test('at the Mac the chat gets nothing; on the phone the full short form and what is still open', async ($, on) => {
  await start([$, on])
  ask = 'popup'
  const a = text(await $.tool.call({ tool: TOOL, action: 'add', question: 'Logujesz się teraz?', context: 'Daikin 2FA', options: ['teraz (poleca)', 'jutro'] }))
  expect(a).toContain('Registered (1). Write nothing about it in chat')
  expect(a).not.toContain('Logujesz')

  ask = 'phone'
  const b = text(await $.tool.call({ tool: TOOL, action: 'add', question: 'Który czat siostry?', options: ['WhatsApp', 'SMS'] }))
  expect(b).toContain('Greg is on the phone')
  expect(b).toContain('1 WhatsApp / 2 SMS')
  expect(b).toContain('wciąż otwarte: (1)')

  await $.prompt.submit({ text: '1 jutro', wait: false, origin: { kind: 'user' } } as never)
  expect(text(await $.tool.call({ tool: TOOL, action: 'list' }))).toBe('(2) Który czat siostry?')

  expect(text(await $.tool.call({ tool: TOOL, action: 'drop', n: 2 }))).toBe('(2) dropped.')
  expect(text(await $.tool.call({ tool: TOOL, action: 'list' }))).toBe('No open questions.')
  ask = 'popup'
})

test('a pane that is no orchestrator is sent to AskUserQuestion, nothing is registered', async ($, on) => {
  await start([$, on])
  group = ''
  const r = text(await $.tool.call({ tool: TOOL, action: 'add', question: 'Wysłać?' }).catch(String))
  group = 'home\n'
  expect(r).toContain('AskUserQuestion')
  expect(text(await $.tool.call({ tool: TOOL, action: 'list' }))).toBe('No open questions.')
})

test('ORCH voice is refused every call: its questions go to the voice list', async ($, on) => {
  await start([$, on])
  group = 'voice\n'
  for (const args of [{ action: 'add', question: 'Wysłać?' }, { action: 'list' }])
    expect(text(await $.tool.call({ tool: TOOL, ...args } as never).catch(String))).toContain('pytanie na listę')
  group = 'home\n'
  expect(text(await $.tool.call({ tool: TOOL, action: 'list' }))).toBe('No open questions.')
})

test('the pane shows the context on a click, and an option answers it', async ($, on) => {
  await start([$, on])
  await $.tool.call({ tool: TOOL, action: 'add', question: 'Zmieniamy oba wpisy?', context: 'Stary token czyta lab.', options: ['oba (poleca)', 'tylko nowy'] })

  const ui = await $.ui.mount({
    plugin: 'qpanel',
    component: 'Pane',
    requestId: 'qpanel',
    surface: 'terminal',
    props: { title: 'Pytania i decyzje', isFocused: true, bodyColumns: 60, placement: 'dock', scroll: { offset: 0, bodyRows: 30 }, view: {} },
  } as never)
  expect((await ui.find({ type: 'Text', text: /tina-oven/ }))?.text).toContain('worker Sonnet high')
  await ui.press({ key: 't-q1-' + NOW })
  expect((await ui.find({ type: 'Markdown' }))?.props?.text).toBe('Stary token czyta lab.')
  await ui.press({ key: 'o-q1-' + NOW + '-0' })
  expect(sent).toContain('1 oba (poleca)')
  await ui.unmount()
})

test('an option pressed in the panel closes its question at once, like an answer typed in chat', async ($, on) => {
  await start([$, on])
  await $.tool.call({ tool: TOOL, action: 'add', question: 'Pierwsze?', options: ['tak'] })
  await $.tool.call({ tool: TOOL, action: 'add', question: 'Drugie?', options: ['szkic (poleca)', 'nie'] })
  const ui = await $.ui.mount({
    plugin: 'qpanel',
    component: 'Pane',
    requestId: 'qpanel',
    surface: 'terminal',
    props: { title: 'Pytania i decyzje', isFocused: true, bodyColumns: 60, placement: 'dock', scroll: { offset: 0, bodyRows: 30 }, view: {} },
  } as never)
  await ui.press({ key: 't-q2-' + NOW })
  await ui.press({ key: 'o-q2-' + NOW + '-0' })
  expect(sent).toContain('2 szkic (poleca)')
  expect(text(await $.tool.call({ tool: TOOL, action: 'list' }))).toBe('(1) Pierwsze?')
  await ui.unmount()
})
