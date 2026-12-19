#!/usr/bin/env bash
# Third-party skills that track upstream main, checked on every apply.
# Runs after 30-agent-skills-sync (same stage, name sorts later).
# Every dir installed here holds .upstream-sha (the upstream commit it came from):
# - an unchanged SHA skips the download (hallmark's tarball is ~60 MB);
# - stage 30's rsync --delete leaves dirs with that file alone;
# - a dir with that file whose name left UPSTREAM is removed here.
# Offline or a failed fetch keeps the copy already in place and says why on
# stderr; never fails the apply.

set -u

# <owner/repo> <path of the skill dir inside the repo>; installed under the
# last path part (skills/hallmark → ~/.claude/skills/hallmark).
UPSTREAM=(
  "cloudflare/security-audit-skill skills/security-audit"
  "nutlope/hallmark skills/hallmark"
)

TARGET="${HOME}/.claude/skills"
STAMP=".upstream-sha"

fail() { # <name> <reason>
  local why="${2//$'\n'/; }"
  if [[ -f "$TARGET/$1/SKILL.md" ]]; then
    echo "upstream skills: $1 NOT updated, keeping the old copy: ${why:0:300}" >&2
  else
    echo "upstream skills: $1 NOT installed: ${why:0:300}" >&2
  fi
}

if ! mkdir -p "$TARGET" 2>/dev/null; then
  echo "upstream skills: cannot create $TARGET, skipping" >&2
  exit 0
fi

names=()
for entry in "${UPSTREAM[@]}"; do
  read -r repo path <<<"$entry"
  name="${path##*/}"
  names+=("$name")
  dest="$TARGET/$name"

  if ! out="$(GIT_TERMINAL_PROMPT=0 git -c credential.helper= \
      -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=20 \
      ls-remote "https://github.com/${repo}.git" refs/heads/main 2>&1)"; then
    fail "$name" "git ls-remote ${repo}: $out"
    continue
  fi
  sha="${out%%[[:space:]]*}"
  if [[ ! "$sha" =~ ^[0-9a-f]{40}$ ]]; then
    fail "$name" "${repo} has no main branch"
    continue
  fi
  if [[ -f "$dest/SKILL.md" && "$(cat "$dest/$STAMP" 2>/dev/null)" == "$sha" ]]; then
    continue
  fi

  tmp="$(mktemp -d)"
  top="${repo##*/}-${sha}"
  if ! err="$( { set -o pipefail
        curl -fsSL --max-time 300 "https://codeload.github.com/${repo}/tar.gz/${sha}" \
          | tar -xzf - -C "$tmp" "$top/$path"; } 2>&1)"; then
    fail "$name" "download/unpack of ${repo}@${sha:0:7}: $err"
  elif [[ ! -f "$tmp/$top/$path/SKILL.md" ]]; then
    fail "$name" "${repo}@${sha:0:7} has no ${path}/SKILL.md"
  else
    printf '%s\n' "$sha" >"$tmp/$top/$path/$STAMP"
    # Swap through a sibling so a failed write never leaves half a skill.
    old="$TARGET/.${name}.upstream-old"
    rm -rf "${old:?}"
    if [[ -e "$dest" ]] && ! err="$(mv "$dest" "$old" 2>&1)"; then
      fail "$name" "cannot replace ${dest}: $err"
    elif ! err="$(mv "$tmp/$top/$path" "$dest" 2>&1)"; then
      [[ -e "$old" ]] && mv "$old" "$dest"
      fail "$name" "cannot write ${dest}: $err"
    else
      rm -rf "${old:?}"
      echo "upstream skills: ${repo} → ${name} (${sha:0:7})"
    fi
  fi
  rm -rf "${tmp:?}"
done

# Drop what this script installed earlier but UPSTREAM no longer lists.
for stamp in "$TARGET"/*/"$STAMP"; do
  [[ -f "$stamp" ]] || continue
  dir="${stamp%/*}"
  keep=0
  for n in "${names[@]}"; do [[ "${dir##*/}" == "$n" ]] && keep=1; done
  if [[ $keep -eq 0 ]]; then
    rm -rf "${dir:?}" && echo "upstream skills: removed ${dir##*/} (no longer in UPSTREAM)"
  fi
done
exit 0
