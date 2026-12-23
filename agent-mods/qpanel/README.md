# qpanel

Keeps the orchestrator's open questions and today's decisions beside the chat, so a reply carries one line per question.

- Only an orchestrator window (`orch-group --pane`) registers a question, through `mcp__qpanel__ask` with its context and options; any other agent is refused and told to use `AskUserQuestion`. ORCH voice is refused too: its questions go to the voice list (`voice-inbox`). The mod picks the digit (N) and tells the model what to write: at the Mac nothing at all (the band shows it); when `greg-where` says Greg is on the phone (Collie draws no mods), the short phone form plus "wciąż otwarte: (N)".
- Your "N <words>" in chat closes question N.
- The band above the prompt says how many questions wait (a gold chip, "2 PYTANIA CZEKAJĄ") and how many decisions came today. Press it, `q`, or run `/pytania` for the pane: click a question for its context and answer buttons, click a decision for its reason.
- Decisions come from `~/Code/personal/bazgroly/orch/<group>/decisions.md`, only in an orchestrator window.
- Questions are kept per session, so `claude --resume` brings them back; lists untouched for 7 days are dropped.
