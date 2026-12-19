import type { Peek, Pr } from '../types'

type Check = { name?: string; context?: string; status?: string; conclusion?: string; state?: string; detailsUrl?: string; startedAt?: string }
type View = { number: number; url: string; state?: string; isDraft?: boolean; mergeStateStatus?: string; reviewDecision?: string; statusCheckRollup?: Check[] }
type PeekView = View & {
  title?: string
  author?: { login?: string }
  isDraft?: boolean
  additions?: number
  deletions?: number
  changedFiles?: number
}

const FAILED = new Set(['FAILURE', 'TIMED_OUT', 'CANCELLED', 'ACTION_REQUIRED', 'STARTUP_FAILURE', 'ERROR'])

// A re-run check shows up once per run in statusCheckRollup (a failed run re-run green stays as FAILURE/CANCELLED).
// Keep the newest run per name / context; a run with no start yet is queued, so the newest. Same rule as workpr.nu `work-pr newest-checks`.
const startKey = (c: Check) => (!c.startedAt || c.startedAt.startsWith('0001') ? '~' : c.startedAt)
export function newestChecks(checks: Check[]): Check[] {
  const latest = new Map<string, Check>()
  for (const c of checks) {
    const key = c.name ?? c.context ?? 'check'
    const seen = latest.get(key)
    if (!seen || startKey(c) >= startKey(seen)) latest.set(key, c)
  }
  return [...latest.values()]
}

// CheckRun has status/conclusion, StatusContext has state.
export function summarize(view: View): Pr {
  const pr: Pr = {
    number: view.number,
    url: view.url,
    state: view.state ?? 'OPEN',
    pass: 0,
    fail: 0,
    pending: 0,
    failed: [],
    merge: view.mergeStateStatus ?? '',
    review: view.reviewDecision ?? '',
    e2eRun: null,
  }
  for (const c of newestChecks(view.statusCheckRollup ?? [])) {
    const result = c.state ?? (c.status === 'COMPLETED' ? c.conclusion : 'PENDING') ?? 'PENDING'
    if (result === 'PENDING' || result === 'EXPECTED' || result === '') pr.pending += 1
    else if (FAILED.has(result)) {
      const name = c.name ?? c.context ?? '?'
      pr.fail += 1
      pr.failed.push(name)
      if (pr.e2eRun === null && /e2e/i.test(name)) pr.e2eRun = /\/actions\/runs\/(\d+)/.exec(c.detailsUrl ?? '')?.[1] ?? null
    } else pr.pass += 1
  }
  return pr
}

// The tuios rail's `$pr` value: "#N", "#N draft", "#N merged" or "#N closed".
export const railPr = (view: View) =>
  view.state && view.state !== 'OPEN' ? `#${view.number} ${view.state.toLowerCase()}` : view.isDraft ? `#${view.number} draft` : `#${view.number}`

export const needsRebase = (pr: Pr) => pr.merge === 'DIRTY' || pr.merge === 'BEHIND'

// `owner/repo` from a PR url, the -R that gh run download needs.
export const repoOf = (url: string) => /github\.com\/([^/\s]+\/[^/\s]+)\/pull\//.exec(url)?.[1] ?? null

// The first PR link in a prompt: a full URL, never a bare #n (too many false hits).
export const PR_LINK = /https:\/\/github\.com\/[^/\s]+\/[^/\s]+\/pull\/\d+/

export function summarizePeek(view: PeekView, names: Record<string, string>): Peek {
  const login = view.author?.login ?? '?'
  return {
    ...summarize(view),
    title: view.title ?? '',
    author: names[login.toLowerCase()] ?? (Object.keys(names).length > 0 ? `${login} (unknown)` : login),
    isDraft: view.isDraft ?? false,
    additions: view.additions ?? 0,
    deletions: view.deletions ?? 0,
    files: view.changedFiles ?? 0,
  }
}

// people.md rows: | Full name | GitHub | Slack ID | … ; logins may sit in backticks.
export function namesFrom(markdown: string): Record<string, string> {
  const names: Record<string, string> = {}
  for (const line of markdown.split('\n')) {
    const cells = line.split('|').map(c => c.trim().replace(/`/g, ''))
    const [, name, login] = cells
    if (!name || !login || name === 'Full name' || /^-+$/.test(name)) continue
    names[login.toLowerCase()] = name
  }
  return names
}
