---
description: Always run outward-facing text (PRs, reviews, issues, Slack, mail) through greg-voice; Slack as Greg through g-slack
alwaysApply: true
---

# Outward-Facing Text: Always Voice It

Every text that leaves the machine for other people (PR titles and bodies, reviews, inline comments, replies to reviewers, issues and comments, Slack, mail to firms and offices, release notes) goes through **`greg-voice`** before it is posted, created or sent, unasked; its "What the text may say" section is part of the pass. Not for code, commit messages (own rule), config or AI artifacts. `humanizer` only for text not in his voice (docs, a README, someone else's draft), never before or after `greg-voice`.

- **One register everywhere**, code review included: casual, point-first; exact paths, line numbers and versions stay, the stiff wrapper goes, a terse nit stays terse; template scaffolding (changesets, `Reference`/`Fixes #`/`Closes #`, checklists, templated headings, tables, code blocks) stays untouched.
- **A skill that drafts the text** (`g-pr-review`) still gets `greg-voice` over the draft. `Unknown skill g-pr` outside a work repo: read `~/Code/dotfiles/agent-skills/g-pr/SKILL.md` and still voice it; a skill that didn't load never waives the pass (52aae6e7).
- **The first draft he sees is already voiced** (prose and popup `preview`, 68513abd), and **every new draft or edit after his remark gets a full pass** over the whole text: a skill loaded for an earlier comment doesn't voice the next ("puszczałeś przez greg voice?" came twice after hand edits).
- **His own pasted draft is not rewritten**: "popraw / uzupełnij" fixes typos, marks added points `propozycja` and unchecked ones "nie weryfikowałem"; `greg-voice` only on request (e4228afc).
- **Slack: send through `g-slack`, as Greg** (reply, opinion, decision, DM): his user token, no footer; never the claude.ai MCP `slack_send_message` (stamps `*Sent using* @Claude`). Automation needing no judgement (`g-pr-bump`, scheduled notifications, daily briefs) keeps its footer. A request to another team: one thread, one message per ask (`greg-voice`).
- **Text committed to a shared repo is English** (skills, docs, comments): the whole touched file, frontmatter and trigger lists too.
- **UI strings you write** (messages, alerts, empty states, tooltips): short sentences, no `;`, no `—` (two sentences instead); one look for `[;—]` in the diff ("te copy jest ai generated, ma `;`").
- **A reader's example is the spec**: copy its format line for line (blocks, line length, labels, markup or its absence); carry nothing over from the old format (sections, bullets, bold, ticket numbers, counters, estimates) and add nothing it doesn't show unless Greg asks (`g-cycle-daily` took 3 drafts). After changing the skill or command that produces it, one draft-only run on real data, compared with the example, before committing.
- **Before drafting an issue on someone else's repo**: `gh issue list -R <owner/repo> --search "<keywords>" --state all`; a hit → a comment (+1 with our case) instead, its number in your first line (72209d68).
