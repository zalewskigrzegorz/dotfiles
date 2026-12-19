---
description: Atomic facts go to Hindsight shared memory (mcp__hindsight__retain), never to local memory files; MemPalace is the session archive to search before saying you have no context. Overrides Claude Code's built-in auto-memory.
alwaysApply: true
---

# AI Memory Location

Atomic facts go to **Hindsight** (shared memory on the lab). This overrides Claude Code's auto memory: **never write under `~/.claude/projects/.../memory/`** (the old `memory.legacy-*/` is a read-only audit trail).

- **Save**: `mcp__hindsight__retain(content="…", context="<topic>")`, one call per claim in one or two complete sentences (`metadata.project` comes from a hook, don't set it). In: preferences, project facts, corrections, decisions with rationale, pointers to external resources. Out: plans/specs/analyses (bazgroly), in-progress state (TodoWrite / plan), anything in a CLAUDE.md or git history, product docs.
- **Hindsight tools absent or failing to connect**: say once "`/mcp` → reconnect hindsight", then retain the pending facts; never skip the save, never fall back to the memory dir (4c753594).
- **Recall**: `recall(query, max_tokens=512)` for raw records (guard denies it without `max_tokens`; `budget` is not the lever), `reflect(query)` for a narrative. Details: skill `memory`.

## MemPalace: what happened, next to Hindsight's what is true

A passive session archive (a hook checkpoints every session); neither is the other's fallback. Never write to it by hand (`mempalace_add_drawer` …); the one manual write is `/save`.

**Search it instead of saying you have no context** when Greg refers to earlier work ("wróćmy do", "co ustaliliśmy", "kontynuuj", "jak to wtedy zrobiliśmy", bare "resume"/"continue"/"wracamy"), says he already got something ("podawałeś mi", "mówiłeś że", "gdzie to zapisałeś"), or you enter a repo with fresh history and `recall` gave facts without the story: `mempalace_search` (guard caps `limit` at 3) and `recall`. A rare literal token (name, file, command) → `bin/mp-search` (vector-only ranking gave "dagr" → DataGrip with `bm25_score: 0.0`; it adds BM25). MCP down → `mempalace search "<query>"`. Open a `.jsonl` transcript only for a session the content points to, never by mtime; never `rg` across all transcripts (guard denies it).
