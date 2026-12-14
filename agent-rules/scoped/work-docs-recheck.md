---
paths: "docs/**/*.md"
---

# Work monorepo — docs checks

- **Before committing a `docs/` edit** run `pnpm recheck <files> --format=table --skip-rule recheck/skill-length --skip-rule recheck/pitch-reading-time`. Paragraphs ≤6 sentences; fix in the same commit (3 "split paragraph" commits followed a red CI check, 833e525c). `recheck` is a root script, not a bin: `pnpm exec recheck` fails with `Command "recheck" not found`, which is the wrong command, not a clean result.
