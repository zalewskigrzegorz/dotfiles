import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { Decision, Question } from '../types'

const questions = atom({ plugin: 'qpanel', key: 'questions' } as const, [])
const decisions = atom({ plugin: 'qpanel', key: 'decisions' } as const, [])
const expanded = atom({ plugin: 'qpanel', key: 'expanded' } as const, [])

const PANE = 'qpanel'
const TOOL = 'mcp__qpanel__ask'
const POLL_MS = 30_000
const KEEP_MS = 7 * 24 * 3600_000
const DIGITS = [1, 2, 3, 4, 5, 6, 7, 8, 9, 0]
// Mocha Neon (docs/mocha-neon-palette.md).
const C = { base: '#1E1E2E', gold: '#FFD700', lavender: '#9580FF', pink: '#FF80BF', green: '#50FA7B' }

const DESCRIPTION = `Registers an orchestrator's question for Greg in the side panel, with its context, so the chat carries one line. Any other agent is refused: it asks with AskUserQuestion.
Call action=add before you ask Greg anything in prose: question (one sentence, at most 12 words), context (Markdown, 3-10 lines: what this is about, what you checked, what each option changes), options (up to 3 short labels, the recommended one first with "(poleca)"). The tool picks the digit (N) Greg answers with and tells you what to write in chat. At the Mac that is nothing at all: no "❓ (N)" line, no context, no options, because the band and the panel show them.
Greg answers with "N <words>" in chat; that closes the question by itself. Call action=drop with n when a question no longer matters. action=list gives the open ones.
While questions stay open, a reply never repeats or re-asks them. Only on the phone (the tool says so) a status ends with one line "wciąż otwarte: (N) (M)".
AskUserQuestion stays for a decision that must stop you until Greg answers.`

// shortcut: digits come back in order after the last one used, skipping open ones; ten open questions refuse an eleventh.
export function nextDigit(all: readonly Question[]): number | null {
  const open = new Set(all.filter(q => q.status === 'open').map(q => q.n))
  const last = all.at(-1)?.n
  const start = last === undefined ? 0 : DIGITS.indexOf(last) + 1
  for (let i = 0; i < DIGITS.length; i++) {
    const d = DIGITS[(start + i) % DIGITS.length]!
    if (!open.has(d)) return d
  }
  return null
}

// "3 tak", "7", "(7) jutro": a single leading digit, then a space or the end. "1Password" and "2026 ..." do not match.
export function parseAnswer(text: string): { n: number; rest: string } | null {
  const m = /^\s*\(?(\d)\)?(?:\s+([\s\S]*))?$/.exec(text)
  return m ? { n: Number(m[1]), rest: (m[2] ?? '').trim() } : null
}

export function parseDecisions(md: string, day: string): Decision[] {
  return md
    .split('\n')
    .filter(l => l.startsWith(day))
    .map(l => l.split('|').map(s => s.trim()))
    .filter(p => p.length >= 3)
    .map(([when = '', slug = '', decision = '', ...reason]) => ({ time: when.slice(11, 16), slug, decision, reason: reason.join(' | ') }))
}

// Polish plural: 1 pytanie, 2-4 pytania (not 12-14), 5+ pytań.
export function plural(n: number, one: string, few: string, many: string) {
  const form = n === 1 ? one : n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 12 || n % 100 > 14) ? few : many
  return `${n} ${form}`
}

const openOnes = (all: readonly Question[]) => all.filter(q => q.status === 'open')
const stillOpen = (all: readonly Question[], except?: number) =>
  openOnes(all).filter(q => q.n !== except).map(q => `(${q.n})`).join(' ')

// The list lives in $.store under the session id, so \`claude --resume\` finds it.
type Saved = { at: number; questions: Question[] }
const key = async ($: EngineInterface) => `s:${await $.session.id()}`
async function commit($: EngineInterface, fn: (list: Question[]) => Question[]) {
  await update($, questions, fn)
  await $.store.set(await key($), { at: await $.clock.now(), questions: await read($, questions) } satisfies Saved)
}

// Closes open question n. Chat and panel both end here: a prompt the plugin submits itself never reaches its own prompt.submit hook.
async function close($: EngineInterface, n: number, answer: string) {
  if (!openOnes(await read($, questions)).some(q => q.n === n)) return
  await commit($, list => list.map(q => (q.n === n && q.status === 'open' ? { ...q, status: 'answered', answer } : q)))
}

async function run($: EngineInterface, argv: string[]) {
  const r = await $.process.run(argv).catch(() => null)
  return r?.exitCode === 0 ? r.stdout : ''
}

// greg-where's "ask": popup = at the Mac; text or phone = the panel is out of sight (Collie draws no mods).
async function atMac($: EngineInterface) {
  try {
    const ask = (JSON.parse(await run($, ['greg-where'])) as { ask?: string }).ask
    return ask !== 'phone' && ask !== 'text'
  } catch {
    return true
  }
}

// The group this pane orchestrates, '' for any other pane. Read per call: tuios-orch may mark the pane after the start.
async function orchGroup($: EngineInterface) {
  const pane = await $.env.get('TUIOS_PANE_ID')
  return pane ? (await run($, ['orch-group', '--pane', pane])).trim() : ''
}

let decisionsFile = ''
async function pollDecisions($: EngineInterface) {
  if (!decisionsFile) return
  const day = new Date(await $.clock.now()).toISOString().slice(0, 10)
  const list = parseDecisions(await run($, ['cat', decisionsFile]), day)
  await update($, decisions, () => list)
}

async function toggle($: EngineInterface) {
  if ((await $.ui.panes()).some(p => p.id === PANE)) return void (await $.ui.close({ id: PANE }))
  const opened = await $.ui.open({ id: PANE, title: 'Pytania i decyzje' })
  if (!opened.isPlaced) $.ui.toast('Panel czeka na miejsce: poszerz okno Claude')
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await $.tool.register({
      name: 'ask',
      description: DESCRIPTION,
      isDeferred: false,
      inputSchema: {
        type: 'object',
        properties: {
          action: { type: 'string', enum: ['add', 'drop', 'list'] },
          question: { type: 'string', description: 'add: one sentence, at most 12 words, Greg\'s language' },
          context: { type: 'string', description: 'add: Markdown, 3-10 lines, shown when Greg clicks the question' },
          options: { type: 'array', items: { type: 'string' }, description: 'add: up to 3 short labels, recommended first' },
          n: { type: 'number', description: 'drop: the question digit' },
        },
        required: ['action'],
      },
    })
    await $.command.register({ name: 'pytania', description: 'Open or close the pane with open questions and today\'s decisions' }).catch(() => {})

    const now = await $.clock.now()
    const mine = await key($)
    for (const k of await $.store.keys()) {
      if (!k.startsWith('s:')) continue
      const saved = (await $.store.get(k)) as Saved | undefined
      if (!saved || now - saved.at > KEEP_MS) await $.store.delete(k)
      else if (k === mine && (await read($, questions)).length === 0) await update($, questions, () => saved.questions)
    }

    // Decisions only in an orchestrator's window: its group names the file.
    const group = await orchGroup($)
    const home = await $.env.get('HOME')
    decisionsFile = group && home ? `${home}/Code/personal/bazgroly/orch/${group}/decisions.md` : ''
    void pollDecisions($).catch(() => {})
    $.clock.every(POLL_MS, () => void pollDecisions($).catch(() => {}))
    return next(e)
  })

  on('command.run', { command: 'pytania' }, async $ => {
    await toggle($)
    return { text: '' }
  })

  on('tool.call', { tool: TOOL }, async ($, e) => {
    // Nobody watches the ORCH voice window: a question there would wait for ever.
    if ((await orchGroup($)) === 'voice')
      return { deny: 'ORCH voice has no panel: pytanie na listę. voice-inbox reply <n> --type pytanie --say "…", or voice-inbox add --type pytanie outside a case.' }
    const all = await read($, questions)

    if (e.action === 'add') {
      const question = typeof e.question === 'string' ? e.question.trim() : ''
      if (!question) return { deny: 'add needs a question.' }
      if (!(await orchGroup($))) return { deny: 'Not registered: the panel holds only an orchestrator\'s questions. Ask this with AskUserQuestion (2-4 options, Greg can always type his own answer), never in prose.' }
      const n = nextDigit(all)
      if (n === null) return { deny: 'Ten questions are open: drop the stale ones first (action=drop).' }
      const options = Array.isArray(e.options) ? e.options.filter((o): o is string => typeof o === 'string').slice(0, 3) : []
      const q: Question = { n, question, context: typeof e.context === 'string' ? e.context.trim() : '', options, status: 'open', at: await $.clock.now() }
      await commit($, list => [...list, q].slice(-30))
      if (await atMac($)) return { result: `Registered (${n}). Write nothing about it in chat: no "❓ (${n})" line, no "wciąż otwarte". Greg sees it in his panel.` }
      const others = stillOpen([...all, q], n)
      const tail = others ? `\nThen one line: "wciąż otwarte: ${others}".` : ''
      const opts = options.map((o, i) => `${i + 1} ${o}`).join(' / ')
      return {
        result: `Registered (${n}). Greg is on the phone, where the panel does not show. Write, at most 6 lines and nothing else: "❓ (${n}) ${question}"${opts ? `, the options one per line (${opts})` : ''}, then "odpisz cyfrą".${tail}`,
      }
    }

    if (e.action === 'drop') {
      const target = openOnes(all).find(q => q.n === e.n)
      if (!target) return { deny: `No open question (${String(e.n)}). Open: ${stillOpen(all) || 'none'}.` }
      await commit($, list => list.map(q => (q === target || (q.n === target.n && q.status === 'open') ? { ...q, status: 'dropped' } : q)))
      return { result: `(${target.n}) dropped.` }
    }

    if (e.action === 'list') {
      return { result: openOnes(all).map(q => `(${q.n}) ${q.question}`).join('\n') || 'No open questions.' }
    }

    return { deny: 'action must be add, drop or list.' }
  })

  // Greg's "N ..." in chat closes question N.
  on('prompt.submit', async ($, e, next) => {
    const a = e.command || e.isMeta ? null : parseAnswer(e.text)
    if (a) await close($, a.n, a.rest)
    return next(e)
  })

  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    const open = openOnes(await read($, questions))
    const today = await read($, decisions)
    if (e.props.hasSurvey || (open.length === 0 && today.length === 0)) return next(e)
    const { Box, Button, Text } = $.ui.resolve(e)
    const below = await next(e)
    return (
      <Box flexDirection="column">
        <Box>
          {/* "\\" focuses the band, then the letter presses its Button. */}
          <Text dimColor>{'\\ '}</Text>
          <Button key="qpanel" plain hotkey="q" label="pytania" onPress={() => void toggle($)}>
            {open.length > 0 && (
              <Text backgroundColor={C.gold} color={C.base} bold>
                {' ● '}
                {plural(open.length, 'PYTANIE CZEKA', 'PYTANIA CZEKAJĄ', 'PYTAŃ CZEKA')}{' '}
              </Text>
            )}
            {open.length > 0 && today.length > 0 && <Text>  </Text>}
            {today.length > 0 && <Text color={C.lavender}>{plural(today.length, 'decyzja', 'decyzje', 'decyzji')} dziś</Text>}
            <Text color={C.pink}>  ▸ otwórz</Text>
          </Button>
        </Box>
        {below}
      </Box>
    )
  })

  on('ui.render', { component: 'Pane', requestId: PANE }, async ($, e) => {
    const { Box, Button, Markdown, Text } = $.ui.resolve(e)
    const all = await read($, questions)
    const today = await read($, decisions)
    const open = await read($, expanded)
    const flip = (id: string) => () => void update($, expanded, l => (l.includes(id) ? l.filter(x => x !== id) : [...l, id]))
    const answer = (q: Question, label: string) => async () => {
      await close($, q.n, label)
      await $.prompt.submit({ text: `${q.n} ${label}`, asUser: true })
    }
    const live = openOnes(all)
    const done = all.filter(q => q.status === 'answered').slice(-3)

    return (
      <Box flexDirection="column">
        <Text bold>Pytania</Text>
        {live.length === 0 && <Text dimColor>nic nie czeka</Text>}
        {live.map(q => {
          const id = `q${q.n}-${q.at}`
          const isOpen = open.includes(id)
          return (
            <Box key={id} flexDirection="column">
              <Button key={`t-${id}`} plain label={`(${q.n}) ${q.question}`} onPress={flip(id)}>
                <Text>
                  <Text color={C.gold}>({q.n}) </Text>
                  {q.question}
                  <Text dimColor> {isOpen ? '▾' : '▸'}</Text>
                </Text>
              </Button>
              {isOpen && q.context && <Markdown key={`c-${id}`} text={q.context} />}
              {isOpen && q.options.length > 0 && (
                <Box>
                  {q.options.map((o, i) => (
                    <Button key={`o-${id}-${i}`} label={`${q.n} ${o}`} onPress={answer(q, o)} />
                  ))}
                </Box>
              )}
            </Box>
          )
        })}
        {done.map(q => (
          <Text dimColor wrap="truncate-end">
            ✓ ({q.n}) {q.question}
            {q.answer ? ` → ${q.answer}` : ''}
          </Text>
        ))}

        <Text> </Text>
        <Text bold>Decyzje dziś</Text>
        {today.length === 0 && <Text dimColor>{decisionsFile ? 'brak' : 'tylko w oknie orkiestratora'}</Text>}
        {today.map((d, i) => {
          const id = `d${i}-${d.time}`
          return (
            <Box key={id} flexDirection="column">
              <Button key={`t-${id}`} plain label={`${d.slug} ${d.decision}`} onPress={flip(id)}>
                <Text wrap="truncate-end">
                  <Text dimColor>{d.time} </Text>
                  <Text color={C.lavender}>{d.slug}</Text> {d.decision}
                </Text>
              </Button>
              {open.includes(id) && d.reason && <Text dimColor>  {d.reason}</Text>}
            </Box>
          )
        })}
      </Box>
    )
  })
}
