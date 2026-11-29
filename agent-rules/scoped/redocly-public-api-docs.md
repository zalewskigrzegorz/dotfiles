---
paths: "docs/intranet/**, docs/platform/customization/reunite-api/**"
---

# Work monorepo — public API docs build

- **`pnpm public-api:build` leaves `docs/intranet/pnpm-lock.yaml` dirty**: `git checkout -- docs/intranet/pnpm-lock.yaml` before `git pull`.
- **`openapi.yaml` only from `pnpm public-api:build`.** On a conflict take main's and rebuild.
- **Two flakes seen 2026-11-29** (CE Redoc `ATTR_ERROR_TYPE`, `realm-plus-build-reports.yaml`): check the same check is red on other PRs, `gh run rerun --failed` once, report as "not diagnosed" (43d869a0).
