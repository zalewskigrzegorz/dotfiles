// pr-watch-open — right-click handler for the Gzyms gh-prs plugin
// (dot_config/private_gzyms/config.toml.tmpl: `right_click = "BUTTON=right ..."`).
//
// BUTTON=right → gh-dash flow: open/switch to a tuios session running `gh dash`
//                (my work PRs). Reuses the `gh-dash` session if it exists.
//                No-ops cleanly when tuios is not installed.
// otherwise    → kick a bin/pr-watch poll in the background and return.
//
// It used to also drive the SketchyBar pr_watch popup (left click, row and
// event clicks); that went with SketchyBar.
//
// scriptc's spawnSync has no `detached` option and no async spawn, so the
// background poll is handed to `sh -c '... &'`, which backgrounds and returns
// immediately.

import { spawnSync } from "node:child_process";
import { accessSync, constants, existsSync } from "node:fs";
import { join } from "node:path";

function home(): string {
  return process.env.HOME ?? "";
}

function sourceEnvVar(file: string, name: string): string {
  const r = spawnSync(
    "bash",
    ["-c", `source "$1" 2>/dev/null; printf '%s' "$${name}"`, "bash", file],
    { encoding: "utf8" },
  );
  if (r.status !== 0) return "";
  return (r.stdout ?? "").trim();
}

function isExecutable(path: string): boolean {
  try {
    accessSync(path, constants.X_OK);
    return true;
  } catch {
    return false;
  }
}

// `tuios ls --json` is a bare array of sessions; with no daemon it lists the
// saved ones and exits 3 without starting one.
function tuiosSessions(bin: string): { name?: string; branch?: string }[] {
  const r = spawnSync(bin, ["ls", "--json"], { encoding: "utf8" });
  try {
    return JSON.parse(r.stdout ?? "") as { name?: string; branch?: string }[];
  } catch {
    return [];
  }
}

function ghDash(): void {
  const tuiosBin = process.env.TUIOS_BIN || "/opt/homebrew/bin/tuios";
  let repoDir = process.env.PR_WATCH_REPO_DIR || "";
  if (repoDir === "") {
    // Work monorepo path lives in the private work.env (restored by sync).
    // Bash's `repo_dir="${WORK_MONOREPO_DIR:-}"` runs regardless of whether
    // the file exists, so it also picks up an already-exported
    // WORK_MONOREPO_DIR (e.g. nushell's work-env.nu autoload) even when
    // work.env is missing — replicate that fallback here too.
    const workEnv = join(home(), ".local/state/dotfiles/secrets/work.env");
    if (existsSync(workEnv)) {
      repoDir = sourceEnvVar(workEnv, "WORK_MONOREPO_DIR");
    } else {
      repoDir = process.env.WORK_MONOREPO_DIR || "";
    }
  }
  if (repoDir === "") {
    console.error("pr-watch-open: set PR_WATCH_REPO_DIR or restore work.env (run sync)");
    return;
  }
  const label = process.env.PR_WATCH_DASH_LABEL || "📋 gh-dash";
  if (!isExecutable(tuiosBin)) return;

  const ws = "gh-dash";
  if (!tuiosSessions(tuiosBin).some((s) => s?.name === ws)) {
    const made = spawnSync(tuiosBin, ["new", ws, "--detach", "--cwd", repoDir], { stdio: "ignore" });
    if (made.status !== 0) return;
    spawnSync(tuiosBin, ["set-session-name", "-s", ws, label], { stdio: "ignore" });
    // keys typed while nushell's line editor starts are dropped, so wait for
    // the first prompt to go quiet before typing into the session's window
    spawnSync(tuiosBin, ["wait-for", "window-idle", "-s", ws, "--idle", "500", "--timeout", "10000"], { stdio: "ignore" });
    spawnSync(tuiosBin, ["send-text", "-s", ws, "gh dash\n"], { stdio: "ignore" });
  }
  // Gzyms runs this outside every pane: this switches the one attached client
  spawnSync(tuiosBin, ["switch-session", ws], { stdio: "ignore" });
  // bring the terminal forward so the focus jump is actually visible
  spawnSync("open", ["-a", "Ghostty"], { stdio: "ignore" });
}

function refresh(): void {
  const prWatch = join(home(), "Code/dotfiles/bin/pr-watch");
  spawnSync("sh", ["-c", `"$1" >/dev/null 2>&1 &`, "sh", prWatch], { stdio: "ignore" });
}

function main(): void {
  process.env.PATH = `/opt/homebrew/bin:${process.env.PATH ?? ""}`;

  if ((process.env.BUTTON || "left") === "right") {
    ghDash();
  } else {
    refresh();
  }
}

main();
