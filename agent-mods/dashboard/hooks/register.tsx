import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { BgTask, Crew, CrewAgent } from '../types'

// The other mods keep the data and the logic; dashboard only draws it, in one line and one pane.
const items = atom({ plugin: 'agenda', key: 'items' } as const, [])
const pr = atom({ plugin: 'pr-band', key: 'pr' } as const, null)
const nudges = atom({ plugin: 'nudge-band', key: 'nudges' } as const, { standup: 0, retro: 0 })

const bg = atom({ plugin: 'dashboard', key: 'bg' } as const, [])
const crew = atom({ plugin: 'dashboard', key: 'crew' } as const, { agents: [], subagents: 0 })

const PANE = 'dashboard'
const POLL_MS = 15_000
const KEEP_DONE = 30

// The last non-empty line of a log tail, every escape sequence and control character stripped (a log may set titles or links).
export const lastLine = (tail: string) =>
  tail
    .replace(/\x1b(?:\[[0-?]*[ -/]*[@-~]|\][^\x07\x1b]*(?:\x07|\x1b\\)|[PX^_][^\x1b]*\x1b\\|.)/g, '')
    .replace(/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]/g, '')
    .split(/\r?\n|\r/)
    .map(l => l.trim())
    .filter(Boolean)
    .at(-1) ?? ''
// A watcher prints the same status with a new clock time each minute: compare without the times.
const sameLine = (a: string, b: string) => a.replace(/\b\d{1,2}:\d{2}(:\d{2})?\b/g, '') === b.replace(/\b\d{1,2}:\d{2}(:\d{2})?\b/g, '')
export const failedLine = (line: string) => /exit(ed)?( with)? code [1-9]|\btimeout\b|\bfailed\b|\berror\b/i.test(line)

// Agents this session started: parent session or starting pane is ours. Waiting on Greg first. Names and status come from other processes: stripped like a log line.
type ListedAgent = { window_id: string; session: string; name: string; state: string; needs_you?: boolean; agent_session_id?: string; subagents?: number; meta?: { now?: string }; parent?: { agent_session_id?: string }; started_by?: { window?: string } }
export const crewOf = (data: { agents?: ListedAgent[] }, sid: string, pane: string): Crew => {
  const all = data.agents ?? []
  const agents: CrewAgent[] = all
    .filter(a => a.agent_session_id !== sid && (a.parent?.agent_session_id === sid || (!!pane && a.started_by?.window === pane)))
    .map(a => ({ window: a.window_id, session: a.session, name: lastLine(a.name), state: a.state, needsYou: !!a.needs_you, now: lastLine(a.meta?.now ?? '') }))
    .sort((a, b) => Number(b.needsYou) - Number(a.needsYou))
  return { agents, subagents: all.find(a => a.agent_session_id === sid)?.subagents ?? 0 }
}

async function pollCrew($: EngineInterface) {
  // Worktree workers live in other sessions, but --all-sessions needs the pane's admin grant: else this session only.
  const list = (scope: string[]) => $.process.run(['tuios', 'list-agents', ...scope, '--json']).catch(() => null)
  const wide = await list(['--all-sessions'])
  const session = await $.env.get('TUIOS_SESSION')
  const r = wide?.exitCode === 0 ? wide : session ? await list(['-s', session]) : null
  if (!r || r.exitCode !== 0) return
  const next = crewOf(JSON.parse(r.stdout), await $.session.id(), (await $.env.get('TUIOS_PANE_ID')) ?? '')
  await update($, crew, () => next)
}

// One row per description: the newest run speaks for it, earlier finished runs only count.
export type BgGroup = { desc: string; last: BgTask; running: number; finished: number }
export const groupBg = (tasks: readonly BgTask[]): BgGroup[] => {
  const groups = new Map<string, BgGroup>()
  for (const t of tasks) {
    const g = groups.get(t.desc) ?? { desc: t.desc, last: t, running: 0, finished: 0 }
    groups.set(t.desc, { ...g, last: t.state === 'running' || g.last.state !== 'running' ? t : g.last, running: g.running + (t.state === 'running' ? 1 : 0), finished: g.finished + (t.state === 'running' ? 0 : 1) })
  }
  return [...groups.values()]
}

const ago = (ms: number) => (ms < 60_000 ? `${Math.round(ms / 1000)} s` : `${Math.round(ms / 60_000)} min`)

// shortcut: the payload carries no output path, so it is globbed from the layout Claude Code 2.1 uses; fix if it moves.
async function outputFile($: EngineInterface, id: string): Promise<string> {
  const sid = await $.session.id()
  const r = await $.process.run(['sh', '-c', `ls /private/tmp/claude-$(id -u)/*/${sid}/tasks/${id}.output`]).catch(() => null)
  return r?.stdout.split('\n')[0]?.trim() ?? ''
}

async function poll($: EngineInterface) {
  const live = (await read($, bg)).filter(t => t.state === 'running')
  if (live.length === 0) return
  const now = await $.clock.now()
  for (const t of live) {
    const tail = await $.process.run(['tail', '-n', '40', t.file]).catch(() => null)
    const last = lastLine(tail?.stdout ?? '') || t.last
    // The background shell holds the file open while it runs.
    const open = await $.process.run(['lsof', '-t', '--', t.file]).catch(() => null)
    const running = !!open?.stdout.trim()
    const state: BgTask['state'] = running ? 'running' : failedLine(last) ? 'failed' : 'done'
    await update($, bg, list =>
      list.map(x =>
        x.id === t.id ? { ...x, last, repeats: sameLine(last, x.last) ? x.repeats + 1 : 0, state, endedAt: running ? undefined : now } : x,
      ),
    )
    if (!running) $.ui.toast(`${state === 'failed' ? '✗' : '✓'} background: ${t.desc}`, { timeoutMs: 10_000 })
  }
  // Finished ones stay for a look; only the newest few.
  await update($, bg, list => {
    const done = list.filter(x => x.state !== 'running')
    return list.filter(x => x.state === 'running' || done.indexOf(x) >= done.length - KEEP_DONE)
  })
}

async function openLog($: EngineInterface, t: BgTask) {
  const session = await $.env.get('TUIOS_SESSION')
  if (!session) return void $.ui.toast(`log: ${t.file}`)
  // Workspace 3 is the session's back room; 1 is nu, 2 is claude (workctl).
  await $.process.run([
    'tuios', 'new-window', '-s', session, `bg: ${t.desc.slice(0, 30)}`, '--workspace', '3', '--', 'less', '-R', '-~',
    '-PsF=follow   /=search   q=quit', '+F', t.file,
  ])
  await $.process.run(['tuios', 'select-workspace', '-s', session, '3'])
}
// Mocha Neon, the statusline's colours (docs/mocha-neon-palette.md).
const C = { green: '#50FA7B', red: '#FF6B9D', gold: '#FFD700', peach: '#FF8C42', cyan: '#8BE9FD', lavender: '#9580FF', pink: '#FF80BF' }

const AGENT_LABEL: Record<string, string> = {
  working: 'agent working',
  waiting: 'agent waits for you',
  done: 'agent finished',
  failed: 'agent failed',
}
type Row = { status: string; note?: string; agent?: { state: string } }
const extraOf = (i: Row) => [i.note, i.agent && i.status !== 'done' ? AGENT_LABEL[i.agent.state] : undefined].filter(Boolean).join(', ')

const needsRebase =(merge: string) => merge === 'DIRTY' || merge === 'BEHIND'
// A merged or closed PR: its checks and merge state no longer matter, only that it is done.
const ended = (p: { state: string }) => p.state === 'MERGED' || p.state === 'CLOSED'
// Check names come from CI config: only plain characters go into a prompt.
export const cleanChecks = (names: readonly string[]) => names.map(n => n.replace(/[^\p{L}\p{N} ._()/,:-]/gu, '').slice(0, 60)).join(', ')

async function toggle($: EngineInterface) {
  if ((await $.ui.panes()).some(p => p.id === PANE)) return void (await $.ui.close({ id: PANE }))
  void pollCrew($).catch(() => {})
  const opened = await $.ui.open({ id: PANE, title: 'Dashboard' })
  if (!opened.isPlaced) $.ui.toast('Dashboard waits for room: widen the Claude window')
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    $.clock.every(POLL_MS, () => void poll($).catch(() => {}))
    $.clock.every(POLL_MS, () => void pollCrew($).catch(() => {}))
    // The band counts agents from the first frame, not 15 s after a start or /reload-plugins.
    void pollCrew($).catch(() => {})
    // validate warns that Claude Code ships /dashboard: a refusal must not skip the polls above.
    await $.command
      .register({ name: 'dashboard', description: 'Open or close the pane with agents, background tasks, items, the PR, standup and retro' })
      .catch(() => {})
    return next(e)
  })

  // A command the model sent to the background joins the "Background" list.
  on('tool.call', { tool: 'Bash' }, async ($, e, next) => {
    const r = await next(e)
    // The command already ran: a failure here must never run it again, so no .catch with next.
    try {
      const id = 'result' in r && !r.isError ? r.result?.backgroundTaskId : undefined
      const file = id ? await outputFile($, id) : ''
      if (id && file) {
        const task: BgTask = { id, desc: e.description ?? e.command.slice(0, 60), file, last: '', repeats: 0, state: 'running', startedAt: await $.clock.now() }
        await update($, bg, list => [...list, task])
      }
    } catch {
      // the list misses one task; the command's own result goes on untouched
    }
    return r
  })

  on('command.run', { command: 'dashboard' }, async $ => {
    await toggle($)
    return { text: '' }
  })

  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    const all = await read($, items)
    const p = await read($, pr)
    const n = await read($, nudges)
    const tasks = await read($, bg)
    const { agents } = await read($, crew)
    if (e.props.hasSurvey || (all.length === 0 && p === null && n.standup === 0 && n.retro === 0 && tasks.length === 0 && agents.length === 0)) return next(e)

    const { Box, Button, Text } = $.ui.resolve(e)
    const count = (s: string) => all.filter(i => i.status === s).length
    const running = tasks.filter(t => t.state === 'running').length
    const failed = tasks.filter(t => t.state === 'failed').length
    const asking = agents.filter(a => a.needsYou).length
    const waiting = all.some(i => i.agent?.state === 'waiting' && i.status !== 'done')
    // Words, not a lone icon: "⚙ 2" read as two workers.
    const parts = [
      agents.length > 0 && (
        <Text key="agents">
          <Text color={C.cyan}>{agents.length} {agents.length === 1 ? 'agent' : 'agents'}</Text>
          {asking > 0 ? <Text color={C.pink}> ({asking} needs you)</Text> : null}
        </Text>
      ),
      (running > 0 || failed > 0) && (
        <Text key="bg">
          {running > 0 ? <Text color={C.cyan}>{running} bg</Text> : null}
          {failed > 0 ? <Text color={C.red}> ✗{failed}</Text> : null}
        </Text>
      ),
      // ◐ and ⧗ draw wider than their one cell: the space after each keeps the digit readable.
      all.length > 0 && (
        <Text key="agenda">
          <Text color={waiting ? C.pink : C.lavender}>☰ </Text>
          <Text color={C.gold}>◐ {count('in_progress')} </Text>
          <Text color={C.cyan}>⧗ {count('queued')} </Text>
          <Text color={C.green}>✓ {count('done')}</Text>
        </Text>
      ),
      p !== null &&
        (ended(p) ? (
          <Text key="pr" color={C.lavender}>
            󰘬 #{p.number} {p.state.toLowerCase()}
          </Text>
        ) : (
          <Text key="pr" color={C.green}>
            󰘬 #{p.number} ✓{p.pass}
            {p.fail > 0 ? <Text color={C.red}> ✗{p.fail}</Text> : null}
            {p.pending > 0 ? <Text color={C.gold}> ⏳{p.pending}</Text> : null}
            {needsRebase(p.merge) ? <Text color={C.peach}> {p.merge.toLowerCase()}</Text> : null}
          </Text>
        )),
      (n.standup > 0 || n.retro > 0) && (
        <Text key="nudges">
          {n.standup > 0 ? <Text color={C.gold}>󰝖 {n.standup}</Text> : null}
          {n.standup > 0 && n.retro > 0 ? ' ' : null}
          {n.retro > 0 ? <Text color={C.lavender}>󰋚 {n.retro}</Text> : null}
        </Text>
      ),
    ].filter(Boolean)
    const below = await next(e)

    return (
      <Box flexDirection="column">
        {/* "o" is pr-band's open, and two plugins on one hotkey press neither. */}
        <Box>
          <Text dimColor>{'\\ '}</Text>
          <Button key="dashboard" plain hotkey="d" label="dashboard" onPress={() => void toggle($)}>
            {parts.flatMap((part, i) => (i === 0 ? [part] : [<Text key={`sep-${i}`} dimColor> │ </Text>, part]))}
          </Button>
        </Box>
        {below}
      </Box>
    )
  })

  on('ui.render', { component: 'Pane', requestId: PANE }, async ($, e) => {
    const { Box, Button, Text } = $.ui.resolve(e)
    const all = await read($, items)
    const p = await read($, pr)
    const n = await read($, nudges)
    const tasks = await read($, bg)
    const { agents, subagents } = await read($, crew)
    const now = await $.clock.now()
    const ask = (text: string) => () => void $.prompt.submit({ text, asUser: true })
    const run = (command: string, args = '') => () => void $.command.run({ command, args })
    const queue = all.filter(i => i.status === 'queued').sort((a, b) => a.order - b.order)
    const ordered = [...all.filter(i => i.status === 'in_progress'), ...queue, ...all.filter(i => i.status === 'done')]
    const groups = groupBg(tasks)
    // Running and failed runs get a row; finished ones fold into one line with counts.
    const rows = [...groups.filter(g => g.last.state === 'running'), ...groups.filter(g => g.last.state === 'failed')]
    const done = groups.filter(g => g.finished > 0 && g.last.state !== 'failed')
    const anyNudge = n.standup > 0 || n.retro > 0
    // Empty sections take no room: one dim line says what is hidden and what each is for.
    const empty = [
      agents.length === 0 && subagents === 0 && 'Agents (none started here)',
      tasks.length === 0 && 'Background',
      all.length === 0 && "Agenda (this session's task queue)",
      p === null && 'PR (none on this branch)',
      !anyNudge && 'To do (standup, retro)',
    ].filter(Boolean)
    const gap = <Text> </Text>

    return (
      <Box flexDirection="column">
        {(agents.length > 0 || subagents > 0) && (
          <Box flexDirection="column">
            <Text>
              <Text bold>Agents</Text>
              <Text dimColor> {agents.length} started here</Text>
            </Text>
            {agents.map(a => {
              const [mark, label, color] = a.needsYou
                ? ['!', 'needs you', C.pink]
                : a.state === 'working'
                  ? ['◐', 'working', C.gold]
                  : a.state === 'idle' || a.state === 'done'
                    ? ['✓', 'done', C.green]
                    : ['·', a.state, undefined]
              return (
                <Box key={`agent-${a.window}`}>
                  <Text color={color}>{mark} </Text>
                  <Button
                    key={`focus-${a.window}`}
                    plain
                    label={a.name}
                    onPress={() => void $.process.run(['tuios', 'focus-window', '-s', a.session, a.window])}
                  />
                  <Text wrap="truncate-end">
                    <Text color={color}> {label}</Text>
                    <Text dimColor>{a.now ? `  ${a.now}` : ''}</Text>
                  </Text>
                </Box>
              )
            })}
            {subagents > 0 && (
              <Text dimColor>
                +{subagents} {subagents === 1 ? 'subagent' : 'subagents'} in agent-board
              </Text>
            )}
            {gap}
          </Box>
        )}

        {tasks.length > 0 && (
          <Box flexDirection="column">
            <Text>
              <Text bold>Background</Text>
              <Text dimColor> {tasks.filter(t => t.state === 'running').length} running</Text>
            </Text>
            {rows.map(({ desc, last: t, running }) => (
              <Box key={`bg-${t.id}`} flexDirection="column">
                <Box>
                  <Text color={t.state === 'failed' ? C.red : C.cyan}>
                    {t.state === 'running' ? '◐' : '✗'} {desc}
                    {running > 1 ? ` ×${running}` : ''}
                  </Text>
                  <Text dimColor> · {ago((t.endedAt ?? now) - t.startedAt)} </Text>
                  <Button key={`log-${t.id}`} plain label="log" onPress={() => void openLog($, t)} />
                </Box>
                <Text wrap="truncate-end" dimColor>
                  {'  '}
                  {t.last || 'no output yet'}
                  {t.repeats > 0 ? `  (unchanged ×${t.repeats + 1})` : ''}
                </Text>
              </Box>
            ))}
            {done.length > 0 && (
              <Text wrap="truncate-end" dimColor>
                finished: {done.map(g => (g.finished > 1 ? `${g.desc} ×${g.finished}` : g.desc)).join(', ')}
              </Text>
            )}
            {gap}
          </Box>
        )}

        {all.length > 0 && (
          <Box flexDirection="column">
            <Text bold>Agenda</Text>
            {ordered.map(i => {
              const mark = i.status === 'queued' ? `[${queue.indexOf(i) + 1}]` : i.status === 'done' ? '✓' : '◐'
              const waiting = i.agent?.state === 'waiting' && i.status !== 'done'
              // The band's legend: gold in progress, cyan queued, green done, pink waits for you.
              const color = waiting ? C.pink : i.status === 'in_progress' ? C.gold : i.status === 'queued' ? C.cyan : C.green
              return (
                <Text wrap="truncate-end">
                  <Text color={color}>{mark} </Text>
                  <Text dimColor={i.status === 'done'} color={waiting || i.status === 'in_progress' ? color : undefined}>
                    {i.id}. {i.title}
                  </Text>
                  {extraOf(i) ? ` (${extraOf(i)})` : ''}
                </Text>
              )
            })}
            {gap}
          </Box>
        )}

        {p !== null && (
          <Box flexDirection="column">
            <Text bold>PR</Text>
            {ended(p) ? (
              <Box flexDirection="column">
                <Text color={C.lavender}>
                  󰘬 #{p.number} {p.state === 'MERGED' ? 'merged' : 'closed'}
                </Text>
                <Box columnGap={2} flexWrap="wrap">
                  <Button key="pr-open" plain hotkey="w" label="open in browser" onPress={() => void $.process.run(['open', p.url])} />
                  <Button key="pr-peek" plain hotkey="p" label="PR peek" onPress={run('pr-peek', String(p.number))} />
                </Box>
              </Box>
            ) : (
              <Box flexDirection="column">
                <Text>
                  <Text color={C.green}>
                    󰘬 #{p.number} ✓{p.pass}
                  </Text>
                  {p.fail > 0 ? <Text color={C.red}> ✗{p.fail}</Text> : null}
                  {p.pending > 0 ? <Text color={C.gold}> ⏳{p.pending}</Text> : null}
                  <Text dimColor>
                    {' '}
                    {p.merge.toLowerCase()}
                    {p.review ? ` · ${p.review.toLowerCase().replace('_', ' ')}` : ''}
                  </Text>
                </Text>
                {p.failed.length > 0 && <Text color={C.red}>failed: {cleanChecks(p.failed)}</Text>}
                <Box columnGap={2} flexWrap="wrap">
                  <Button key="pr-open" plain hotkey="w" label="open in browser" onPress={() => void $.process.run(['open', p.url])} />
                  <Button key="pr-peek" plain hotkey="p" label="PR peek" onPress={run('pr-peek', String(p.number))} />
                  {p.fail > 0 && (
                    <Button
                      key="log"
                      plain
                      hotkey="f"
                      label="log-failed"
                      onPress={ask(`Read gh run view --log-failed for the failed checks of PR #${p.number} (${cleanChecks(p.failed)}) and tell me what failed.`)}
                    />
                  )}
                  {needsRebase(p.merge) && (
                    <Button key="rebase" plain hotkey="r" label="rebase" onPress={ask(`The branch of PR #${p.number} is ${p.merge}: rebase it onto the PR's base and run locally what CI runs.`)} />
                  )}
                </Box>
              </Box>
            )}
            {gap}
          </Box>
        )}

        {anyNudge && (
          <Box flexDirection="column">
            <Text bold>To do</Text>
            <Box columnGap={2} flexWrap="wrap">
              {n.standup > 0 && <Button key="standup" plain hotkey="s" label={`󰝖 standup (${n.standup})`} onPress={run('g-standup')} />}
              {n.retro > 0 && <Button key="retro" plain hotkey="b" label={`󰋚 retro (${n.retro})`} onPress={run('retro-backlog')} />}
            </Box>
            {gap}
          </Box>
        )}

        {empty.length > 0 && <Text dimColor>empty: {empty.join(' · ')}</Text>}
      </Box>
    )
  })
}
