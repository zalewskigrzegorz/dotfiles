# Setapp Apps

Setapp itself is installed through Homebrew when `setapp = true` in `~/.config/chezmoi/chezmoi.toml`.

Individual Setapp apps are managed by Setapp after login, not by Homebrew. Keep the expected apps here and run `scripts/check-setapp-apps.sh` to see what is missing.

List currently installed Setapp apps with:

```bash
scripts/list-setapp-apps.sh
```

On a new Mac, install Setapp with Homebrew, sign in, mark the apps below as favorites in Setapp, then use Setapp's Quick Installation/Install Favorites flow. Setapp exposes that workflow in the app UI; there is no stable Homebrew/CLI interface for installing each Setapp app by name.

A Setapp build keeps its settings in a `-setapp` defaults domain (for example `com.pointum.hazeover-setapp`, HazeOver, dropped 2026-10-25 for the focus dimming of HyprMac, the WM at the time). Track the keys you chose as `defaults write` lines in `run_onchange_after_14-macos-defaults.sh.tmpl`, not the whole plist, which also holds window frames and run time.

## Expected

- [ ] Boom
- [ ] ChatMate for WhatsApp
- [ ] CleanMyMac
- [ ] CleanShot X
- [ ] ClearVPN
- [ ] DisplayBuddy
- [ ] Filepane
- [ ] FocuSee
- [ ] OpenIn
- [ ] Proxyman
- [ ] Spark Mail
- [ ] Timing
- [ ] WiFi Explorer

## OpenIn: picker for Vimma workspaces

OpenIn is the default browser and always shows its picker; the entries `Work`, `Personal` and `Private` open the link in the matching Vimma workspace. The agent workspace is not reachable from outside on purpose: Vimma skips routes into it and `vimma-ctl` asks for `y` in Vimma every time. Open the link in `work` or `personal` and run `:wsmove agent`.

- `bin/openin-vimma <work|personal|private> <url>...` is the one tracked piece of logic. `work` and `personal` call `vimma-open --from openin-<target>`, and `[[routes]] app = "openin-<target>"` in `dot_config/private_vimma/private_config.toml` picks the workspace. `private` calls `vimma --private-window`, because Vimma never routes private windows.
- OpenIn keeps its settings in a Core Data sqlite (`~/Library/Group Containers/4QE86VV38D.app.loshadki.OpenIn/Library/Application Support/OpenIn/local.sqlite`), which is not tracked. Recreate the entries by hand:
  1. OpenIn Settings, tab **Browsers**, under **Applications** click **+** (menu "Add"), then **Add zsh script…**.
  2. Name `Work`, body `exec ~/bin/openin-vimma work "$@"`. Repeat with `personal` and `private`.
  3. Under **Rules** open **Default**, set **Launch** to **All**, and turn **Disabled** on for rules that would skip the picker.
  4. Set OpenIn as the default browser (the **Fix it** button in the same tab).
- Verify: open a link and pick an entry. The OpenIn history (`ZOPENINHISTORYITEM`) shows `userPicked` and the entry, and Vimma's status bar shows `1:work`, `2:personal` or `◆ private`.
