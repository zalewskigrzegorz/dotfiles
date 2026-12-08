# pr-band

Keeps the current branch's pull request in view and tells you when its checks finish.

![pr-band in a Claude Code session](assets/screenshot.png)

- Polls `gh pr view` every 90 s: checks passed, failed and pending, merge state, review state.
- A toast when the pending checks finish, green or red.
- `/pr-peek <number|url>`, or a PR link in your prompt, opens a pane with the PR: title, author, size, checks, and buttons to open it, read the failed logs or rebase.
- Puts the PR number in the tuios window name (`Fix: logowanie #36654`), because the agents view search reads the name and not the rail meta. `bin/os-title` keeps the suffix when a title changes.
- When an e2e check fails, a button downloads the Playwright failure screenshots from the run's artifacts.

Needs the GitHub CLI (`gh`) logged in. The browser button uses `open`, so it works on macOS.
