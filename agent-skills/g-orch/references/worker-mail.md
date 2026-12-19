# Worker mail

Paste into every brief (§2 Brief). A briefed worker follows this when it has to reach the orchestrator or Greg.

- **A worker does not ask who does the work.** A briefed session that finds something outside its brief mails the orchestrator and tells Greg in one line; splitting work is the orchestrator's job (32d3bba3). Mail to a pane in another session: `env -u TUIOS_PANE_ID tuios send-agent-message -s <session> …`, no `--from`, sender named in the text (with the var set it fails `no window found matching`). A draft Greg must read before a popup: mail it (`tuios send-agent-message -w human --from "$TUIOS_PANE_ID" --subject '<one line>' '<text>'`) or put it in the `preview`.
- **First `refused for this pane … admin grant`**: stop, don't resend, queue the report in bazgroly; `tuios pane-grants` once, then the ready `tuios set-pane-grants -s <own session> -w <pane> --grants <current>,admin` into the `sudo` split (ops-traps) with one line (`admin` reaches every session; undo = same command without it). No placeholder, no "how to deliver" popup.
- **Delivered is not read**: after the mail one `tuios list-agents -s <session> --all`; idle → "orkiestrator stoi, nikt tego nie robi", never "zajmie się" (7fd54aaa). `no window found matching` after earlier mails = the pane is gone: send the same report `-w human`, first sentence says so.
