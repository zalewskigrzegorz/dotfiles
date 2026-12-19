---
name: live-test
description: >-
  Run a test Greg performs by hand (shortcuts, clicks, a repro, a device or UI
  check) one step per popup. Use before asking Greg to press, click, look at or
  try anything during a test, and on "przetestujmy", "sprawdźmy na żywo",
  "krok po kroku", "przetestuj ze mną", "zrób test ze mną", "let's test it",
  "hand test".
---

# A live test Greg runs: one step per popup

"jak chcemy testować coś to róbmy krok po kroku" (1d0096be). Any test he does by hand (shortcuts, clicks, a repro):

- **One action per popup**, outcomes as options ("Zrobione, wygląda dobrze" / "Coś nie tak"), expected result in `description`. "Kliknij A, potem B" is two popups; before "kliknij X" check X is visible.
- **Before step one** the starting state (how many windows, which build runs); **before every step** the artifact is still alive (a banner timer, toast or hover is armed only after his "gotowy", or made persistent). **After each answer**: `date +%T`, read the log or state for that window, one line on what it showed, then the next step.
- **A request for "kk" / "dodane" carries the numbered steps in the same message**, never "kroki powyżej". A command that can raise a dialog on a device (phone, watch, router) is announced first: "zaraz na telefonie wyskoczy X, stuknij Y" (40afe755).
- **Machine waits run in the background** (`Monitor`, `run_in_background`) while he tests; his "nie działa" or a screenshot comes first, the wait result after (5874a054).
- **Before a "co widzisz" popup look at the screenshots** the hook attached or Drive's last ~5 min. A log or shot that settles it (`timeout 15 screencapture -x -R x,y,w,h`, `tuios screenshot`) is stated in one sentence; ask him only for the feel ("za szybko?"); threshold steps get a "działa, ale…" option.
- **A dismiss/cancel step never asks for Esc or Ctrl+C** (Esc rejects the popup itself): the options say what to do in the other pane ("Odrzuciłem pytanie w panelu"), or send the key yourself with `tuios send-keys`. **An external event** (Slack reminder, mail, webhook) you fire yourself; his step is "popatrz" or "kliknij".
- **Literal keys** (`prefix+n`, checked with `tuios keybinds list`) and picker filter text ("wpisz `zoom` + Enter"). A TCC grant for a CLI binary: "zaznacz plik i kliknij Open"; you type the path, the file lies in view (`open-here -R <file>`).
- **With an observer** (colleague, QA): announce, wait for "gotowy", one step per his sign, test messages marked as test.
