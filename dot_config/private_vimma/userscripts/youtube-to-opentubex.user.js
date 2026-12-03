// ==UserScript==
// @name         YouTube to OpenTubeX
// @namespace    https://github.com/zalewskigrzegorz/dotfiles
// @version      1.0
// @description  Opens every YouTube video, Short, live, playlist and channel (UC id) on the self-hosted OpenTubeX (opentubex.mrglaszki.com) instead. Keeps t= as the start time and list= as the playlist. Home page, @handles, account and Studio stay on YouTube.
// @match        https://www.youtube.com/*
// @match        https://m.youtube.com/*
// @match        https://youtube.com/*
// @match        https://youtu.be/*
// @run-at       document-start
// @noframes
// @grant        none
// @downloadURL  https://raw.githubusercontent.com/zalewskigrzegorz/dotfiles/master/dot_config/private_vimma/userscripts/youtube-to-opentubex.user.js
// @updateURL    https://raw.githubusercontent.com/zalewskigrzegorz/dotfiles/master/dot_config/private_vimma/userscripts/youtube-to-opentubex.user.js
// ==/UserScript==

const OTX = "https://opentubex.mrglaszki.com/#";

// "90", "90s", "1m30s", "1h2m3s" -> seconds
function seconds(t) {
  if (!t) return 0;
  if (/^\d+s?$/.test(t)) return parseInt(t, 10);
  const m = t.match(/^(?:(\d+)h)?(?:(\d+)m)?(?:(\d+)s)?$/);
  return m ? (+m[1] || 0) * 3600 + (+m[2] || 0) * 60 + (+m[3] || 0) : 0;
}

function target(href) {
  let u;
  try { u = new URL(href); } catch { return null; }
  if (!/(^|\.)youtube\.com$|^youtu\.be$/.test(u.hostname)) return null;
  const p = u.searchParams;
  const watch = (id) => {
    if (!/^[\w-]{11}$/.test(id || "")) return null;
    const q = new URLSearchParams();
    const t = seconds(p.get("t") || p.get("start"));
    if (t) q.set("timestamp", t);
    if (p.get("list")) q.set("playlistId", p.get("list"));
    return OTX + "/watch/" + id + (q.toString() ? "?" + q : "");
  };
  if (u.hostname === "youtu.be") return watch(u.pathname.slice(1));
  const seg = u.pathname.split("/").filter(Boolean);
  if (seg[0] === "watch") return watch(p.get("v"));
  if (["shorts", "live"].includes(seg[0])) return watch(seg[1]);
  if (seg[0] === "playlist" && p.get("list")) return OTX + "/playlist/" + p.get("list");
  if (seg[0] === "channel" && /^UC[\w-]{22}$/.test(seg[1] || "")) return OTX + "/channel/" + seg[1];
  return null;
}

// Self-check hook for a node test; inert in the browser.
if (typeof module !== "undefined") { module.exports = { target, seconds }; } else {
  const go = (href, replace) => {
    const to = target(href);
    if (!to) return false;
    replace ? location.replace(to) : location.assign(to);
    return true;
  };
  go(location.href, true);
  // YouTube is a SPA: catch clicks before its router, and anything that still slips through.
  document.addEventListener("click", (e) => {
    if (e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
    const a = e.target.closest && e.target.closest("a[href]");
    if (a && target(a.href)) { e.preventDefault(); e.stopImmediatePropagation(); go(a.href, false); }
  }, true);
  // yt-navigate-finish bubbles on document, popstate fires on window.
  document.addEventListener("yt-navigate-finish", () => go(location.href, true), true);
  window.addEventListener("popstate", () => go(location.href, true), true);
}
