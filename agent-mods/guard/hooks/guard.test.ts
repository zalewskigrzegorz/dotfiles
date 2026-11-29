import { expect, test } from 'claude-code/testing'

import { agentProblem, ambiguousFirstNames, bareFirstNames, bashProblem, mcpProblem, popupProblems } from './register'

const good = {
  question: 'Który mod budujemy?',
  header: 'Mod',
  multiSelect: false,
  options: [
    { label: 'Strażnik (Recommended)', description: 'Mały, od razu działa.' },
    { label: 'Band', description: 'Widoczny, ale rusza ekranem.' },
  ],
}

test('a clean popup passes', () => {
  expect(popupProblems([good])).toEqual([])
})

test('each popup rule fires', () => {
  const bad = {
    question: 'Bierzemy 1) tańszy czy 2) droższy?',
    header: 'Bardzo długi nagłówek',
    multiSelect: true,
    options: [
      { label: '1) tak', description: '' },
      { label: 'Nie (Recommended)', description: 'x', preview: 'a' },
      { label: 'Other', description: 'x' },
    ],
  }
  const p = popupProblems([bad]).join('\n')
  for (const part of ['over 12 chars', 'lists choices', 'only makes sense', 'no description', 'first option only', 'single-select', 'Other is added'])
    expect(p).toContain(part)
  expect(popupProblems([good, good, good]).join()).toContain('at most 2 questions')
  expect(popupProblems([{ ...good, options: [good.options[0]!] }]).join()).toContain('2-4 options')
  const long = { ...good, options: [{ ...good.options[0]!, preview: 'x\n'.repeat(16) }, good.options[1]!] }
  expect(popupProblems([long]).join()).toContain('over 15 lines')
})

test('digits in names pass, a list of choices in the question does not', () => {
  for (const q of ['Wpisać hasło z 1Password?', 'Odpalamy e2e teraz?', 'Mergujemy PR #31204?', 'Kupujemy 60 sztuk?'])
    expect(popupProblems([{ ...good, question: q }])).toEqual([])
  for (const q of ['Co wolisz: 1) szybko 2) dokładnie?', 'A) teraz czy B) jutro?'])
    expect(popupProblems([{ ...good, question: q }]).join()).toContain('lists choices')
})

test('a popup asking Greg to open a URL is denied', () => {
  expect(popupProblems([{ ...good, question: 'Otwórz https://example.com/settings i kliknij Save?' }]).join()).toContain('browsentic')
  expect(popupProblems([{ ...good, question: 'Wejdź na https://example.com?' }]).join()).toContain('browsentic')
  expect(popupProblems([{ ...good, question: 'Otwórz panel ustawień?' }])).toEqual([])
  expect(popupProblems([{ ...good, question: 'Zostawiamy link https://example.com w PR?' }])).toEqual([])
})

test('agent spawns', () => {
  expect(agentProblem({ model: 'sonnet' })).toBeUndefined()
  expect(agentProblem({ subagent_type: 'fork' })).toBeUndefined()
  expect(agentProblem({})).toContain('names `model`')
  expect(agentProblem({ model: 'opus', isolation: 'worktree' })).toContain('worktree')
})

test('bash traps', () => {
  for (const ok of ['git add agent-mods .gitignore', 'git add -- a.ts', 'grep -E "a|b" x', 'rg -n -e foo', 'git commit -m "fix: x"', "rg -n 'git add -A|rg -E' agent-rules/", 'git commit -m "never git add ."'])
    expect(bashProblem(ok)).toBeUndefined()
  expect(bashProblem('git add -A && git commit -m x')).toContain('git add -A')
  expect(bashProblem('git add .')).toContain('git add -A')
  expect(bashProblem('git commit -m "x\n\nCo-Authored-By: Claude"')).toContain('Co-Authored-By')
  expect(bashProblem('cat f | rg -E "a|b"')).toContain('--encoding')
})

test('a bad popup is denied, then let through after three denies', async ($, on) => {
  on('tool.call', () => ({ result: {} }))
  const bad = { ...good, header: 'Bardzo długi nagłówek' }
  for (let i = 0; i < 3; i += 1) {
    const r = await $.tool.call({ tool: 'AskUserQuestion', questions: [bad] })
    expect(JSON.stringify(r)).toContain('guard: fix the popup')
  }
  const fourth = await $.tool.call({ tool: 'AskUserQuestion', questions: [bad] })
  expect(JSON.stringify(fourth)).not.toContain('guard:')
  const clean = await $.tool.call({ tool: 'AskUserQuestion', questions: [good] })
  expect(JSON.stringify(clean)).not.toContain('guard:')
})

test('a first name several people share is a bare name unless the surname follows', () => {
  const matrix = '| Full name | GitHub |\n|---|---|\n| Anna Nowak | a |\n| Anna Kowal | b |\n| Roman Lis | r |\n| Roman Bak | s |\n| Alan Turing | t |'
  const amb = ambiguousFirstNames(matrix)
  expect([...amb].sort()).toEqual(['anna', 'roman'])
  expect(bareFirstNames('Odpowiedź dla Romana w wątku', amb)).toEqual(['Romana'])
  expect(bareFirstNames('Daj znać Romanowi i Annie', amb)).toEqual(['Romanowi', 'Annie'])
  expect(bareFirstNames('Anna Nowak robi review', amb)).toEqual([])
  expect(bareFirstNames('Alan robi review, Romantyczny adapter też', amb)).toEqual([])
})

test('an unbraced zsh modifier after a variable is denied, ports and paths pass', () => {
  expect(bashProblem('git push origin "$c:refs/heads/x"')).toContain('zsh modifier')
  expect(bashProblem('git show $P:tooling/a.ts')).toContain('zsh modifier')
  expect(bashProblem('git push origin "${c}:refs/heads/x"')).toBeUndefined()
  expect(bashProblem('export PATH=$PATH:/usr/bin')).toBeUndefined()
  expect(bashProblem('curl http://$host:8080')).toBeUndefined()
  expect(bashProblem("rg '$x:t' file")).toBeUndefined()
  expect(bashProblem('git show $r:apps/x.ts')).toContain('zsh modifier')
  expect(bashProblem('git show "$B:src/a.ts"')).toContain('zsh modifier')
  expect(bashProblem('curl $HOST:8080')).toBeUndefined()
  expect(bashProblem('open http://$h:3000')).toBeUndefined()
})

test('tier three traps: bare cat, unsplit $VAR, gh api ?, rtk proxy content, op without AT_MAC', () => {
  const cases: [string, string | undefined][] = [
    ["cat > /tmp/x 2>/dev/null; python3 - <<'EOF'\nprint(1)\nEOF", 'no stdin'],
    ['x=$(cat)', 'no stdin'],
    ['cat', 'no stdin'],
    ["cat > /tmp/x <<'EOF'\nhi\nEOF", undefined],
    ["cat > hook.sh <<'EOF'\nINPUT=$(cat)\nEOF", undefined],
    ['cat a.txt b.txt', undefined],
    ['cat -n a.txt', undefined],
    ['cat < a.txt', undefined],
    ['git log | cat', undefined],
    ['echo "cat"', undefined],
    ['L="mise exec -- ./lde"; $L build', 'word-split'],
    ['L="mise exec -- ./lde" && ${L} build', 'word-split'],
    ['L="mise exec -- ./lde"; ${=L} build', undefined],
    ['msg="hello world"; git commit -m "$msg"', undefined],
    ['d="a b"; ls "$d"', undefined],
    ['gh api repos/o/r/contents/action.yml?ref=abc', 'unquoted `?`'],
    ["gh api 'repos/o/r/contents/action.yml?ref=abc'", undefined],
    ["gh api repos/o/r/issues/1/comments -f body='I'\\''d do it?'", undefined],
    ["gh api repos/o/r/issues/1/comments?x=1 -f body='I'\\''d'", 'unquoted `?`'],
    ['gh api repos/o/r/pulls/1 --jq .title', undefined],
    ['rtk proxy rg -n foo src', 'existence checks'],
    ['rtk proxy rg -C3 foo src', 'existence checks'],
    ['rtk proxy rg -ne foo src', 'existence checks'],
    ['rtk proxy rg --context=2 foo src', 'existence checks'],
    ['rtk proxy rg -l foo src', undefined],
    ['rtk proxy rg --files -g x src', undefined],
    ['rtk proxy rg -o foo min.js', undefined],
    ['rg -n -C3 foo src', undefined],
    ['env -u OP_SERVICE_ACCOUNT_TOKEN timeout 60 op item get x', 'AT_MAC=1'],
    ['AT_MAC=1 env -u OP_SERVICE_ACCOUNT_TOKEN timeout 60 op item get x', undefined],
    ['op whoami', undefined],
  ]
  for (const [cmd, want] of cases) {
    const got = bashProblem(cmd)
    if (want === undefined) expect(got).toBeUndefined()
    else expect(got).toContain(want)
  }
})

test('rule-file traps are denied, their correct forms pass', () => {
  const cases: [string, string | undefined][] = [
    ["rg --type tsx foo src", "-g '*.tsx'"],
    ["rg -n -g '*.ts' -g '*.tsx' foo src", undefined],
    ['rg -l foo src 2>/dev/null', '2>/dev/null'],
    ['rg -n -- "x" src --max-count 3', 'after `--`'],
    ["rg -n -m 3 -- '-x' src", undefined],
    ["rg '(a)\\1' f", 'backreferences'],
    ["rg --pcre2 '(a)\\1' f", undefined],
    ["git diff | grep -v '^\\+\\+\\+'", 'ugrep'],
    ["git diff | grep -E '^\\+[^+]'", undefined],
    ['echo ======', 'command lookup'],
    ['echo "===="', undefined],
    ['echo "$resp" | jq .ok', 'printf'],
    ["printf '%s' \"$resp\" | jq .ok", undefined],
    ['while pgrep -f "artisan import"; do sleep 5; done', 'bracket trick'],
    ['timeout 600 sh -c \'while pgrep -f "[a]rtisan import"; do sleep 5; done\'', undefined],
    ['until gh pr checks 12 | grep -q pass; do sleep 60; done', 'gh-run-wait'],
    ['for i in 1 2 3; do gh run list --limit 1; sleep 30; done', 'gh-run-wait'],
    ['for n in 1 2; do gh pr view $n --json state; done', undefined],
    ['while read n; do gh pr view $n --json state; done < prs', undefined],
    ['gh run download 123', 'fresh dir'],
    ['gh run download 123 -D /tmp/x/run-123', undefined],
    ['bin/gh-run-wait e2e.yml', 'on PATH'],
    ['collie update --help | head -30', '--help | head'],
    ['collie -h', undefined],
    ['pnpm exec tsc e2e/a/spec.ts --noEmit', 'TS5112'],
    ['pnpm exec tsc -p e2e/a/tsconfig.json --noEmit', undefined],
    ['pnpm test -- src/a.spec.ts', 'vitest run'],
    ['pnpm install', 'confirmModulesPurge'],
    ['CI=true pnpm install', 'lockfile'],
    ['pnpm install --config.confirmModulesPurge=false', undefined],
    ['pnpm install zod', undefined],
    ['npx skills add foo/bar@baz', 'skills use'],
    ['rg -l dagr ~/.claude/projects/*/*.jsonl', 'mp-search'],
  ]
  for (const [cmd, want] of cases) {
    const got = bashProblem(cmd)
    if (want === undefined) expect(got).toBeUndefined()
    else expect(got).toContain(want)
  }
})

test('a query that can print a token is denied, narrow ones pass', () => {
  const leak = "cat > q1.sql <<'EOF'\nSELECT s.id, o.slug, o.created_at AS org_created, s.details\nFROM t AS s FINAL\nLEFT JOIN (SELECT id, slug FROM o2 FINAL) AS o ON o.id = s.organization_id\nEOF\ngq.sh - < q1.sql"
  const cases: [string, string | undefined][] = [
    [leak, 'raw JSON column `s.details`'],
    ['docker exec pg psql -U u -d main -At -c "select * from main.users"', 'SELECT *'],
    ['docker exec pg psql -c "select u.* from users u"', 'SELECT u.*'],
    ["gq.sh \"SELECT JSONExtractString(details, 'billingPortalToken') FROM s\"", 'secret-named'],
    ['psql -c "select id, api_key from keys"', 'secret-named'],
    ["gq.sh \"SELECT JSONExtractString(details, 'status') st, count(*) FROM s GROUP BY st\"", undefined],
    ['psql -c "select length(api_key), left(token, 4) from keys"', undefined],
    ["gq.sh \"SELECT arrayFilter(x -> NOT x LIKE '%token%', mapKeys(SpanAttributes)) FROM t\"", undefined],
    ["gq.sh \"SELECT SpanAttributes['http.route'] AS route FROM t\"", undefined],
    ['psql -c "select * except(details) from t"', undefined],
    ["ssh mrglaszki 'docker exec pg psql -c \"select * from users\"'", 'SELECT *'],
    ['psql -c "select substr(token, 1, 200) from keys"', 'secret-named'],
    ['psql -c "select left(token, 40) from keys"', 'secret-named'],
    ['psql -c "select id, details::text from s"', 'raw JSON column'],
    ["gq.sh \"SELECT toString(s.details) FROM s\"", 'raw JSON column'],
    ['psql -c "select id, a || token from s"', 'secret-named'],
    ['psql -c "select left(token, 4) AS token_prefix from keys"', undefined],
    ["rg -n 'select \\* from' src", undefined],
  ]
  for (const [cmd, want] of cases) {
    const got = bashProblem(cmd)
    if (want === undefined) expect(got).toBeUndefined()
    else expect(got).toContain(want)
  }
})

test('mcp calls without a size cap are denied', () => {
  expect(mcpProblem('mcp__hindsight__recall', {})).toContain('max_tokens')
  expect(mcpProblem('mcp__hindsight__recall', { max_tokens: 512 })).toBeUndefined()
  expect(mcpProblem('mcp__mempalace__mempalace_search', { limit: 5 })).toContain('limit: 2')
  expect(mcpProblem('mcp__mempalace__mempalace_search', { limit: 2 })).toBeUndefined()
})

test('a denied command also toasts', async ($, on) => {
  on('tool.call', () => ({ result: {} }))
  const r = await $.tool.call({ tool: 'Bash', command: 'pnpm install' })
  expect(JSON.stringify(r)).toContain('guard:')
})
