---
paths: "apps/**, packages/**, local/**, e2e/**, platform/**, nx.json, pnpm-workspace.yaml, docker-compose.yml"
---

# Work monorepo — status answers are live

- **"Wszystko ogarnięte?" / "nic nie czeka" about PRs is answered from a fresh query**, never from a list hours old: `gh pr list --author @me --state open --json number,title,reviewDecision,statusCheckRollup,updatedAt`, unresolved `reviewThreads` for every PR updated since your last check, and the hour of the check in the answer (03a66382, cfd70c3d).
