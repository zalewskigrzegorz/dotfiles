// ==UserScript==
// @name         Plannotator defaults
// @namespace    zalewskigrzegorz
// @version      2
// @description  Plannotator keeps UI preferences (Vim controls, Vim HUD, key panel, Obsidian, labels, diff options) in cookies, and every Vimma workspace is a separate cookie jar. On a Plannotator page with no seed marker, write the same preferences into this container. Once per jar; wiped cookies seed again.
// @match        http://localhost:*/*
// @match        http://plannotator.localhost:*/*
// @grant        none
// @run-at       document-start
// @updateURL    https://raw.githubusercontent.com/zalewskigrzegorz/dotfiles/master/userscripts/plannotator-defaults.user.js
// @downloadURL  https://raw.githubusercontent.com/zalewskigrzegorz/dotfiles/master/userscripts/plannotator-defaults.user.js
// ==/UserScript==

// Preferences only, copied from the personal container (Plannotator v0.29.19-22: vim, HUD, key panel,
// Obsidian and panel width have no config.json key). Name, plan width and theme stay in config.json.
// Bump MARKER's number after editing PREFS: it re-seeds every container once.
const MARKER = 'plannotator-seed-v1';
const PREFS = {
  "annotate-agent-terminal-side": "left",
  "announce-ask-session-seen": "1",
  "announce-inbox-seen": "1",
  "announce-tui-herdr-seen": "1",
  "auto-close": "3",
  "auto-update": "false",
  "call-flow-enabled": "false",
  "color-theme": "catppuccin",
  "conventional-comments": "false",
  "dark-theme": "catppuccin",
  "default-diff-type": "since-base",
  "default-notes-app": "ask",
  "diagram-shadow": "70",
  "diff-expand-unchanged": "false",
  "diff-font-family": "",
  "diff-font-size": "",
  "diff-hide-whitespace": "false",
  "diff-indicators": "bars",
  "diff-line-bg-intensity": "subtle",
  "diff-line-diff-type": "word-alt",
  "diff-minimap": "auto",
  "diff-overflow": "scroll",
  "diff-power-up": "true",
  "diff-power-up-motion": "still",
  "diff-semantic": "true",
  "diff-show-background": "true",
  "diff-show-line-numbers": "true",
  "diff-style": "split",
  "diff-tab-size": "2",
  "document-font-family": "",
  "document-source-line-numbers": "false",
  "document-text-size": "15",
  "editor-mode": "selection",
  "enter-saves-comment": "false",
  "experimental-edit-suggestions": "false",
  "favicon": "totman",
  "grid-enabled": "true",
  "hide-repo-owner": "false",
  "html-annotate-on-startup": "true",
  "input-method": "drag",
  "light-theme": "plannotator",
  "obsidian-autosave": "false",
  "obsidian-custom-path": "",
  "obsidian-enabled": "true",
  "obsidian-filename-format": "",
  "obsidian-filename-separator": "space",
  "obsidian-folder": "plannotator",
  "obsidian-vault": "%2FUsers%2Fgreg%2FLibrary%2FMobile%20Documents%2FiCloud~md~obsidian%2FDocuments%2FKnowlage",
  "obsidian-vault-browser": "true",
  "panel-width": "284",
  "plan-look-choice-resolved": "true",
  "plan-look-v2": "resolved",
  "plan-width": "wide",
  "review-auto-viewed": "true",
  "review-defaults": "%7B%7D",
  "review-panel-view": "tree",
  "review-show-stage-controls": "true",
  "review-show-viewed-controls": "true",
  "semantic-diff-enabled": "true",
  "sticky-actions-enabled": "true",
  "tater-mode": "false",
  "theme": "system",
  "toc-enabled": "true",
  "token-hover-delay": "300",
  "token-hover-trigger": "hover",
  "vim-hud-enabled": "true",
  "vim-hud-key-panel-enabled": "true",
  "vim-mode-enabled": "true",
};

const has = (name) => document.cookie.split('; ').some((c) => c.startsWith(name + '='));
const set = (name, value) =>
  (document.cookie = `${name}=${value}; path=/; max-age=31536000; SameSite=Lax`);

// Plannotator opens on plannotator.localhost (urlHost in config.json); plain localhost stays matched
// for old sessions. Every dev server on localhost matches, so sniff the shell page for Plannotator's own
// load-failed banner (same HTML in plan, annotate and review modes) before touching cookies.
function isPlannotator() {
  try {
    const x = new XMLHttpRequest();
    x.open('GET', location.href, false);
    x.send();
    return x.status === 200 && x.responseText.includes('plannotator-load-failed');
  } catch {
    return false;
  }
}

if (!has(MARKER) && isPlannotator()) {
  for (const [k, v] of Object.entries(PREFS)) set('plannotator-' + k, v);
  set(MARKER, '1');
}
