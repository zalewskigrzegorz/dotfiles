#!/bin/bash
# Scans file content for accidental secrets before writing.
# Used as a PreToolUse hook for Edit|Write operations.
# On a match it emits an interactive "ask" decision (exit 0) so the user can
# confirm — exit 2 would hard-block and the JSON "ask" would be ignored.

# YOLO kill-switch — see bin/claude-yolo. If this session ran `claude-yolo on`,
# abstain so the yolo-allow catch-all hook auto-allows (bypasses even absolute denies).
if [ -n "${CLAUDE_CODE_SESSION_ID:-}" ] && [ -f "${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/claude-yolo/$CLAUDE_CODE_SESSION_ID" ]; then
  exit 0
fi

# Requires jq for JSON parsing. Allow if missing (don't block the user)
if ! command -v jq >/dev/null 2>&1; then
  exit 0
fi

INPUT=$(cat)
TOOL_NAME=$(echo "$INPUT" | jq -r '.tool_name // empty')
PERMISSION_MODE=$(echo "$INPUT" | jq -r '.permission_mode // ""')

# Extract the content being written
if [ "$TOOL_NAME" = "Write" ]; then
  CONTENT=$(echo "$INPUT" | jq -r '.tool_input.content // empty')
elif [ "$TOOL_NAME" = "Edit" ]; then
  CONTENT=$(echo "$INPUT" | jq -r '.tool_input.new_string // empty')
else
  exit 0
fi

if [ -z "$CONTENT" ]; then
  exit 0
fi

# --- High-confidence secret patterns ---

MATCHES=""

# AWS Access Key IDs
if echo "$CONTENT" | grep -qE 'AKIA[0-9A-Z]{16}'; then
  MATCHES="$MATCHES AWS access key (AKIA...);"
fi

# AWS Secret Access Keys (40 chars base64 after a key assignment)
if echo "$CONTENT" | grep -qiE '(aws_secret_access_key|secret_key)[[:space:]]*[=:][[:space:]]*["\x27]?[A-Za-z0-9/+=]{40}'; then
  MATCHES="$MATCHES AWS secret key;"
fi

# GitHub tokens (PAT, OAuth, App)
if echo "$CONTENT" | grep -qE '(ghp_|gho_|ghs_|ghr_|github_pat_)[a-zA-Z0-9_]{20,}'; then
  MATCHES="$MATCHES GitHub token;"
fi

# OpenAI / Stripe / Anthropic style keys (sk-...)
if echo "$CONTENT" | grep -qE 'sk-[a-zA-Z0-9]{20,}'; then
  MATCHES="$MATCHES API key (sk-...);"
fi

# Slack tokens
if echo "$CONTENT" | grep -qE 'xox[bpras]-[0-9a-zA-Z-]{10,}'; then
  MATCHES="$MATCHES Slack token;"
fi

# Private key blocks
if echo "$CONTENT" | grep -qE -- '-----BEGIN[[:space:]]+(RSA |EC |DSA |OPENSSH )?PRIVATE KEY-----'; then
  MATCHES="$MATCHES private key block;"
fi

# Connection strings with embedded credentials
if echo "$CONTENT" | grep -qE '(mongodb|postgres|mysql|redis|amqp|smtp)(\+[a-z]+)?://[^:[:space:]]+:[^@[:space:]]+@'; then
  MATCHES="$MATCHES connection string with credentials;"
fi

# Generic password/secret/token assignments with literal string values
# Matches: password = "actual_value", SECRET_KEY: 'actual_value', api_token="actual_value"
# Excludes: env var references like process.env.*, os.environ.*, ${...}, $VAR, getenv(...)
# Q/NQ: a bracket expression has no \x27 escape, so the quote goes in via a variable.
# Per line: an env-var reference on one line must not excuse a literal on another.
# Test files skip only this generic check: fixtures like access_token: 'fresh-idp-access'
# forced /yolo on 2026-10-23. The token-shaped patterns above still apply there.
FILE_PATH=$(echo "$INPUT" | jq -r '.tool_input.file_path // ""')
# A UI error-message map whose value was a plain sentence about a wrong login blocked
# three edits (255f38c7), so a value with a space ending in . ! ? is prose and skipped.
# Whitespace alone is not skipped: a passphrase has spaces too.
# A map of bot addresses with an apiKey entry blocked a plain source file (2026-12-23), so
# a value that is only a lowercase, digit-free email address is skipped under an API key or
# token name. Under password/secret it still blocks: a password can look like an address.
Q="[\"']"
NQ="[^\"']"
case "$FILE_PATH" in *.test.* | *.spec.* | */__tests__/*) IS_TEST=1 ;; *) IS_TEST=0 ;; esac
# -o: the exclusions judge each matched value alone, so a sentence elsewhere on the line
# cannot excuse a real secret beside it.
if [ "$IS_TEST" = 0 ] && echo "$CONTENT" | grep -oiE '(password|secret|token|api_key|apikey|api_secret)[[:space:]]*[=:][[:space:]]*'"$Q$NQ"'{8,}'"$Q" \
   | grep -viE '(password|secret|token|api_key|apikey|api_secret)[[:space:]]*[=:][[:space:]]*'"$Q"'?(process\.env|os\.environ|getenv|\$\{|\$[A-Za-z_]|ENV\[|env\()' \
   | grep -vE '[=:][[:space:]]*'"$Q$NQ"'* '"$NQ"'* '"$NQ"'*[.!?]'"$Q"'$' \
   | LC_ALL=C grep -vE '^([Aa][Pp][Ii]_?[Kk][Ee][Yy]|[Tt][Oo][Kk][Ee][Nn])[[:space:]]*[=:][[:space:]]*'"$Q"'[a-z][a-z._-]*@[a-z-]+(\.[a-z-]+)*\.[a-z]{2,}'"$Q"'$' \
   | grep -q .; then
  MATCHES="$MATCHES hardcoded credential;"
fi

if [ -n "$MATCHES" ]; then
  # Ask a human in interactive default mode (could be a test fixture); hard-deny in
  # any autonomous mode where a hook "ask" would be auto-resolved to allow.
  # Must exit 0 — exit 2 hard-blocks and the JSON decision is ignored.
  REASON="Possible secret detected in content:$MATCHES Review carefully before allowing."
  if [ "$PERMISSION_MODE" = "default" ]; then
    DECISION="ask"
  else
    DECISION="deny"
    REASON="$REASON [BLOCKED by auto-mode policy. STOP — do not retry, rephrase, or look for workarounds. Tell Greg to switch to default mode (Shift+Tab) and rerun.]"
  fi
  echo "{\"hookSpecificOutput\":{\"hookEventName\":\"PreToolUse\",\"permissionDecision\":\"$DECISION\",\"permissionDecisionReason\":\"$REASON\"}}"
  exit 0
fi

exit 0
