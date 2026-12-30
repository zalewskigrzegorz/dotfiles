---
description: Local Docker and Postgres are shared with Greg's other sessions — check that nothing else is using them before any drop, restart, recreate or pkill
alwaysApply: true
---

# Local Docker Is Shared: Check Before You Disrupt It

The local stack (work `<co>-*` or LDE `lde-<id>-*` containers, database `main`) is shared with other tuios agents and Greg's long jobs: a session's `drop database main with (force)` once killed a two-hour production dump.

**Disruptive** = `DROP DATABASE` (above all `WITH (force)`), `pg_terminate_backend`, `docker compose up/down/restart`, `docker rm/restart`, image rebuilds, `pnpm start`/`pnpm stop` in the work monorepo, any `pkill`/`killall`. Before one:

1. **Look for other users**: `pg_stat_activity` on the postgres container, `ps` for `pg_dump|pg_restore|psql|docker (exec|run|compose)`, other agents (`ListAgents` / the tuios sidebar). Exact commands: `~/.claude/rules/work-local-stack.md` → "Before a disruptive step" (`Read` it if not in context; it also covers reading and seeding the local DB, shared `lab*` deploys and PR screenshots).
2. **Anything long-running you didn't start → stop and ask Greg**, naming pid, command and runtime; never decide it is stale.
3. **Nothing found → one line, proceed.**

**`tuios hold check local-db` comes first**: exit 1 names the pane and its reason → rule 2 (your own hold gives 1 too).
**Starting a long job yourself** (dump, restore, long migration): `tuios hold take local-db --reason '<what>' --ttl 3h`, after it `tuios hold release local-db`; closing the pane ends it too.
A free hold proves nothing: do the checks above anyway.

- **Never `pkill -f` a broad pattern** (`docker compose -p <co>` matches every session): stop only your task id (`TaskStop`) or a recorded pid.
- **Plain `DROP DATABASE` failing on "being accessed"** is the signal to look, not an obstacle to force.
