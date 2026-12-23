#!/usr/bin/env bash
# Table test for dot_claude/hooks/pre-tool-use/executable_scan-secrets.sh:
# fixture PreToolUse JSON on stdin → allow (no output), ask or deny.
# Pass a path to test another copy, e.g. the deployed ~/.claude/hooks/pre-tool-use/scan-secrets.sh.
# Fake secrets are glued together at run time, so neither the hook nor gitleaks stops this file.
set -u
unset CLAUDE_CODE_SESSION_ID # a session in YOLO mode would make the hook abstain
HERE=$(cd "$(dirname "$0")" && pwd)
HOOK="${1:-$HERE/../../dot_claude/hooks/pre-tool-use/executable_scan-secrets.sh}"
[ -f "$HOOK" ] || { echo "no hook at $HOOK"; exit 1; }
fail=0

run() { # tool mode content [file]
  jq -n --arg t "$1" --arg m "$2" --arg c "$3" --arg f "${4:-/tmp/scratchpad/probe/bot.ts}" \
    '{tool_name:$t,permission_mode:$m,tool_input:{file_path:$f,content:$c,new_string:$c}}' \
    | bash "$HOOK" | jq -r '.hookSpecificOutput.permissionDecision // empty'
}
check() { # expect label content [file]
  got=$(run Write auto "$3" "${4:-}")
  [ "${got:-allow}" = "$1" ] || { echo "FAIL [$2] expected $1, got ${got:-allow}"; fail=1; }
}

at=@ q="'"
mail="robot${at}example.com"
rnd="Zk4v9Qm2""Xt7Lp1Rw"

# An email address under a key named like a credential (a map of bot addresses).
check allow "email under apiKey"  "$(printf '%s\n' 'export const SENDERS = {' "  hub: ${q}noreply${at}example.com${q}," "  apiKey: $q$mail$q," '};')"
check allow "email under API_KEY" "API_KEY = \"$mail\""
check allow "email under token"   "token: ${q}ci-bot${at}mail.example.org$q"

# An email shape is no excuse for a password, or for anything that is not a plain address.
check deny "email under password"  "password: $q$mail$q"
check deny "email under secret"    "api_secret: $q$mail$q"
check deny "digits in address"     "apiKey: ${q}hunter2${at}example.com$q"
check deny "capitals in address"   "apiKey: ${q}Robot${at}Example.com$q"
check deny "no top-level domain"   "apiKey: ${q}robot${at}example$q"
check deny "text after address"    "apiKey: $q$mail/$rnd$q"
check deny "text before address"   "apiKey: $q$rnd:$mail$q"
check deny "secret beside address" "{ apiKey: $q$mail$q, password: $q$rnd$q }"
check deny "secret on next line"   "$(printf '%s\n' "apiKey: $q$mail$q" "token: $q$rnd$q")"

# Literal credentials.
check deny "apiKey"     "apiKey: $q$rnd$q"
check deny "token"      "token = \"$rnd\""
check deny "password"   "password: $q$rnd$q"
check deny "passphrase" "password: ${q}correct horse battery$q"

# Token-shaped values, whatever the key.
check deny "AWS key id"     "id: ${q}AK""IA$(printf 'A%.0s' {1..16})$q"
check deny "AWS secret"     "aws_secret_access""_key = $(printf 'a%.0s' {1..40})"
check deny "GitHub token"   "x: ${q}gh""p_$(printf 'a%.0s' {1..36})$q"
check deny "sk- key"        "x: ${q}s""k-$(printf 'a%.0s' {1..24})$q"
check deny "Slack token"    "x: ${q}xo""xb-$(printf '1%.0s' {1..12})$q"
check deny "private key"    "-----BEGIN RSA PRIVATE"" KEY-----"
check deny "connection URL" "postgres:/""/app:$rnd${at}db.example.com/main"

# Exclusions that were already there.
check allow "env reference" 'apiKey: "${API_KEY}"'
check allow "prose"         "password: ${q}Wrong password, try again.$q"
check allow "test file"     "token: $q$rnd$q" /tmp/x/login.test.ts

got=$(run Write default "apiKey: $q$rnd$q")
[ "$got" = ask ] || { echo "FAIL [default mode] expected ask, got ${got:-allow}"; fail=1; }
got=$(run Edit auto "apiKey: $q$rnd$q")
[ "$got" = deny ] || { echo "FAIL [Edit] expected deny, got ${got:-allow}"; fail=1; }

[ "$fail" = 0 ] && echo PASS
exit "$fail"
