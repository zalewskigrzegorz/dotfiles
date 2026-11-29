---
paths:
  - "bin/screens-sweep"
  - "run_onchange_after_50-screens-sweep-launchd.sh.tmpl"
---

# screens-sweep: a job that deletes

Stage 50's `com.greg.screens-sweep` runs `bin/screens-sweep-tuios` daily at 13:00, which starts `bin/screens-sweep` in a window of a detached tuios session `screens-sweep`. Never point launchd at the sweep directly: almost every screenshot is online-only (`ls -lO` → `dataless`) and Drive refuses to download one for a launchd job (`Resource deadlock avoided`, `fm`: "content the model cannot process"), so from 2026-11-16 to 11-29 every run judged nothing. The sweep: deletes Drive `Screenshots` older than 30 days that Apple's on-device `fm` judges junk (the Drive bin keeps them 30 days). State and log: `~/.local/state/screens-sweep/`.

- **A new or changed deleting job starts with a dry run** printing the file count per class (image, video, gif, other) and 5 examples each; deletion is switched on only after that output. Every class without a model verdict gets an explicit "keep" or "trash" (the first run trashed 3 `.mp4` and 1 `.gif` because only images got a verdict).
- **Delete with `unlink`, never the `trash` CLI**: Drive refuses moving its files to the macOS Trash ("you don't have permission", exit 5; every run 2026-11-16..29 deleted nothing), a plain delete goes to the Drive bin for 30 days (2026-11-30: 1566 files).
- **Test a change under launchd**, not from a pane: `launchctl submit -l <label> -- /bin/sh -c '<cmd> --dry-run --limit 2 …'`, then `launchctl remove`; a pane has the Drive access the job lacks.
