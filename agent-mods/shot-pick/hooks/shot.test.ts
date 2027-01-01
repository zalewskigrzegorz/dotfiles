import { expect, mock, test } from 'claude-code/testing'
import type { TestBody } from 'claude-code/testing'

const RUN = { origin: { kind: 'composer' }, presentation: { isFullscreen: true, columns: 120 } } as const

async function start($: Parameters<TestBody>[0], on: Parameters<TestBody>[1], exitCode: number) {
  const ran: string[][] = []
  on('process.run', (_, e) => (ran.push([...e.argv]), { value: { exitCode, stdout: '', stderr: exitCode ? 'split failed under x' : '', isStdoutTruncated: false, isStderrTruncated: false } }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('command.register', () => ({ value: { command: 'shot' } }))
  await $.session.start({ cwd: '/', surface: 'terminal', isInteractive: true })
  return ran
}

test('/shot <folder> opens the picker under this pane for that folder', async ($, on) => {
  const ran = await start($, on, 0)
  const out = await $.command.run({ command: 'shot', args: '/tmp/e2e-42', ...RUN })
  expect(ran.find(a => a[0] === '/Users/greg/bin/shot-pick')).toEqual(['/Users/greg/bin/shot-pick', '--here', '/tmp/e2e-42'])
  expect(out.text).toBeUndefined()
})

test('a picker that cannot open says why', async ($, on) => {
  await start($, on, 1)
  const out = await $.command.run({ command: 'shot', args: '', ...RUN })
  expect(out.text).toBe('shot-pick: split failed under x')
})

// What bin/shot-pick left for this pane, and what the mod did with it in two seconds.
async function drop($: Parameters<TestBody>[0], on: Parameters<TestBody>[1], text: string, isFilled: boolean) {
  const clock = mock.clock(on)
  mock.env(on, { TUIOS_PANE_ID: 'w7' })
  const files = new Map([['/Users/greg/Library/Caches/shot-pick/to/w7', text]])
  const filled: string[] = []
  on('fs.exists', (_, e) => ({ value: files.has(e.path) }))
  on('fs.read', (_, e) => ({ value: files.get(e.path) ?? '' }))
  on('fs.remove', (_, e) => (files.delete(e.path), { value: undefined }))
  on('prompt.fill', (_, e) => (filled.push(`${e.mode} ${e.text}`), { isFilled }))
  await start($, on, 0)
  await clock.advance(2_000)
  return { filled, left: files.size }
}

test('paths left for this pane go in at the cursor, once', async ($, on) => {
  expect(await drop($, on, '"/a b.png" "/c.png" ', true)).toEqual({ filled: ['insert "/a b.png" "/c.png" '], left: 0 })
})

test('a dialog in the way leaves them to the picker', async ($, on) => {
  expect((await drop($, on, '"/a.png" ', false)).left).toBe(1)
})

test('anything but quoted paths is dropped unread', async ($, on) => {
  expect(await drop($, on, 'rm the repo', true)).toEqual({ filled: [], left: 0 })
})
