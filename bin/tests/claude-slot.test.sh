#!/usr/bin/env bash
# Tests for bin/claude-slot: the two slots of the lab, the closed settings of its two agents, and the gate.
# A home of its own and a sham claude; no session starts.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$HERE/../claude-slot"
TMP=$(mktemp -d); trap 'kill $(cat "$TMP"/pid.* 2>/dev/null) 2>/dev/null; rm -rf "$TMP"' EXIT
fail() { echo "FAIL $*"; exit 1; }
export HOME="$TMP/home"; REPO="$HOME/Code/home-lab"
mkdir -p "$HOME/.local/bin" "$REPO/services/x" "$REPO/.git" "$TMP/link"
cat > "$HOME/.local/bin/claude" <<'EOF'
#!/bin/bash
# sham: says how it was started, then stays until killed (or ends at once with --version)
printf '%s\0' "$@" > "$HOME/args.$$"; env > "$HOME/env.$$"; pwd > "$HOME/cwd.$$"
[ "$1" = --version ] && { echo sham; exit 0; }
exec sleep 60
EOF
chmod +x "$HOME/.local/bin/claude"
up() { for _ in $(seq 1 60); do [ -s "$HOME/cwd.$1" ] && return 0; sleep 0.05; done; fail "$2: did not start"; }

# ── slots ──
"$SCRIPT" voice > /dev/null 2>&1 & v=$!; echo $v > "$TMP/pid.v"; up $v voice
"$SCRIPT" agent "do it" > /dev/null 2>&1 & a=$!; echo $a > "$TMP/pid.a"; up $a agent
"$SCRIPT" free voice && fail "voice is not free"; "$SCRIPT" free agent && fail "agent is not free"
out=$("$SCRIPT" agent third 2>&1) && fail "a third claude started"
[[ "$out" = *zajęte* ]] || fail "third: $out"
[ "$(ls "$HOME"/cwd.* | wc -l | tr -d ' ')" = 2 ] || fail "a third claude ran"
ln -s "$SCRIPT" "$TMP/link/claude"
out=$("$TMP/link/claude" hello 2>&1) && fail "claude typed by hand took a third place"; [[ "$out" = *zajęte* ]] || fail "by hand: $out"
[ "$("$TMP/link/claude" --version)" = sham ] || fail "--version needs no slot"
kill -9 $a; wait $a 2>/dev/null
"$SCRIPT" free agent || fail "the slot is not free after kill -9"
"$TMP/link/claude" --model opus "by hand" > /dev/null 2>&1 & h=$!; echo $h > "$TMP/pid.h"; up $h "by hand"
[ "$(tr '\0' '|' < "$HOME/args.$h")" = "--model|opus|by hand|" ] || fail "by hand: arguments changed"
"$SCRIPT" agent again > /dev/null 2>&1 && fail "by hand holds the second place"
kill $h; wait $h 2>/dev/null
"$SCRIPT" free agent || fail "the slot is not free after a normal end"
"$SCRIPT" free voice && fail "voice lost its slot"
# a restart of voice: the old one is still dying, the new one waits for the place instead of giving up
( sleep 1; kill -9 $v ) & "$SCRIPT" voice > /dev/null 2>&1 & v2=$!; disown $v; echo $v2 > "$TMP/pid.v"; up $v2 "voice after a restart"
"$SCRIPT" nobody 2> /dev/null && fail "an unknown role started"
# asking whether a place is free holds it for a moment: a start in that moment must not read as taken
kill -9 $a 2> /dev/null; python3 -I -c 'import fcntl, sys, time; f = open(sys.argv[1], "a"); fcntl.flock(f, fcntl.LOCK_EX); print("held", flush=True); time.sleep(1)' "$HOME/.local/state/claude-slot/agent.lock" > "$TMP/held" &
for _ in $(seq 1 60); do [ -s "$TMP/held" ] && break; sleep 0.05; done
"$SCRIPT" agent "do it" > /dev/null 2>&1 & a=$!; echo $a > "$TMP/pid.a"; up $a "agent behind a probe"

# ── how the two are started ──
arg() { python3 -I - "$HOME/args.$1" "$2" <<'EOF'
import sys
a = open(sys.argv[1], "rb").read().decode().split("\0")[:-1]
print(a[a.index(sys.argv[2]) + 1] if sys.argv[2] != "last" else a[-1])
EOF
}
for p in $v2 $a; do
  tr '\0' '\n' < "$HOME/args.$p" > "$TMP/args"
  for f in --restricted --strict-mcp-config; do grep -qx -- "$f" "$TMP/args" || fail "started without $f"; done
  [ "$(arg $p --permission-mode)" = dontAsk ] || fail "mode"
  arg $p --settings | jq -e '.permissions.defaultMode == "dontAsk" and .disableClaudeAiConnectors and (.permissions.allow | index("Bash") == null and index("Bash(*)") == null)
    and ([.hooks.PreToolUse[].hooks[].command | select(test("claude-slot.? gate"))] | length == 1)
    and ([.hooks.SessionStart, .hooks.Stop, .hooks.PreToolUse, .hooks.UserPromptSubmit | .[].hooks[].command | select(startswith("tuios agent-hook"))] | length == 4)' > /dev/null || fail "settings: $(arg $p --settings)"
  arg $p --settings | jq -r '.hooks.PreToolUse[].hooks[].command' | grep -oE '/[^ "'"'"']+\.sh' | while read -r f; do [ -f "$f" ] || { echo "no guard $f"; exit 1; }; done || fail "a guard hook is missing"
  grep -qiE '^--.*(dangerously|bypass)' "$TMP/args" && fail "YOLO"
done
[ "$(arg $v2 --tools)" = Bash ] || fail "tools of voice: $(arg $v2 --tools)"
[ "$(arg $a --tools)" = "Bash,Read,Edit,Write,Grep,Glob" ] || fail "tools of the agent: $(arg $a --tools)"
[ "$(arg $a last)" = "do it" ] || fail "the order does not reach the agent"
arg $v2 --append-system-prompt | grep -q "Never by voice" || fail "voice does not know what is never done by voice"
[ "$(cat "$HOME/cwd.$a")" = "$(cd "$REPO" && pwd -P)" ] || fail "cwd of the agent"
[ -z "$(ls -A "$(cat "$HOME/cwd.$v2")")" ] || fail "voice works in an empty folder"
# the daemon of the lab carries the 1Password token in its environment, its windows inherit it
kill -9 $v2; wait $v2 2>/dev/null
OP_SERVICE_ACCOUNT_TOKEN=x WORK_SLACK_POSTER_TOKEN=x SSH_AUTH_SOCK=x TUIOS_PANE_ID=p1 "$SCRIPT" voice > /dev/null 2>&1 & v=$!; echo $v > "$TMP/pid.v"; up $v "voice, env"
grep -qE '^(OP_|WORK_|SSH_)' "$HOME/env.$v" && fail "secrets in the environment"
grep -qx TUIOS_PANE_ID=p1 "$HOME/env.$v" || fail "the pane id is needed"
rm -rf "$REPO.gone"; mv "$REPO" "$REPO.gone"; "$SCRIPT" agent x 2>&1 | grep -q "home-lab" || fail "no copy of the repo: must say so"; mv "$REPO.gone" "$REPO"

# ── the gate ──
gate() { # role tool json -> 0 passes, 1 denied
  jq -n --arg t "$2" --argjson i "$3" '{tool_name: $t, tool_input: $i}' | (cd "$REPO" && "$SCRIPT" gate "$1") > "$TMP/out" 2> "$TMP/err"; local c=$?
  [ $c = 0 ] || [ $c = 2 ] || fail "gate $1 $3: exit $c lets the call through: $(cat "$TMP/err")"
  [ $c = 0 ]
}
bash_() { gate "$1" Bash "$(jq -n --arg c "$2" '{command: $c}')"; }
ok() { bash_ "$1" "$2" || fail "$1 needs: $2 ($(cat "$TMP/err"))"; }
no() { bash_ "$1" "$2" && fail "$1 must not run: $2"; }

ok voice 'voice-inbox'
ok voice 'voice-inbox show 12'
ok voice 'voice-inbox pass 12 home --note "krótka uwaga; z & i | w środku"'
ok voice $'voice-inbox reply 12 --say \'Dwie linie.\nDruga $(nic) \x60nic\x60 && dalej\''
ok voice "voice-inbox reply 12 --say 'To jest it'\\''s ok'"
ok voice 'voice-inbox set 12 --status "w toku"'
ok voice "orch-mail home --subject '[głos] 12: ask' 'treść'"
ok voice 'orch-mail work x'
ok voice 'orch-mail gzyms x'
ok voice 'tuios read-agent-messages -w "$TUIOS_PANE_ID" --unread'
ok voice "lab-agent order 12 'sprawdź usługi'"
ok voice 'lab-agent'
for r in voice agent; do
  for c in 'hostname' 'cat .env' 'ls' 'env' 'echo x' 'claude -p x' 'claude-slot agent x' 'claude-yolo on' 'tuios-orch --restart voice' 'bash -c ls' 'ssh minis' 'op read op://a/b/c' \
    'git push origin main' 'docker exec x sh' 'docker restart x' 'docker inspect x' 'docker compose up -d' 'docker run x' 'voice-inbox tick' 'lab-agent tick' 'curl http://x' 'systemctl --user stop x' \
    'tuios send-text -w x hi' 'tuios start-agent claude' 'chezmoi apply' '' '   ' "'"; do no $r "$c"; done
done
first() { [ "$1" = voice ] && echo 'voice-inbox show 1' || echo 'docker ps'; }
for r in voice agent; do
  f=$(first $r); ok $r "$f"
  for c in "$f; id" "$f && id" "$f || id" "$f | id" "$f & id" "$f &" "$f \$(id)" "$f \`id\`" "$f \"\$(id)\"" "$f \"\`id\`\"" "$f \$HOME" "$f \"\$HOME\"" "$f"$'\n'"id" "$f"$'\r'"id" "$f > /tmp/x" "$f < /etc/passwd" \
    "$f <(id)" "$f \\"$'\n'"id" "A=1 $f" "PATH=/tmp $f" "env $f" "command $f" "exec $f" "timeout 5 $f" "/tmp/$f" "./$f" "~/$f" "($f)" "{ $f; }" "$f *" "$f # x" "$f {a,b}" "$f 'open" "$f \"open" "!$f"; do no $r "$c"; done
done
# a file handed over as details would put any file of the home on the Slack list
for c in "voice-inbox reply 1 --say x --details-file /home/greg/.env" "voice-inbox reply 1 --say x --detail /x" "voice-inbox reply 1 --say x --d=/x" "voice-inbox reply 1 --say x --de'tails'-file /x" 'voice-inbox reply 1 --say x "--details-file" /x'; do no voice "$c"; done
# only a group, never a window id
for c in 'orch-mail 98dc987e x' 'orch-mail 98dc987e-ade2-4931-926e-08b20cb2cad8 x' 'orch-mail voice x' 'orch-mail --flush voice' 'orch-mail' 'orch-mail homer x' \
  'tuios read-agent-messages -w other --unread' 'tuios read-agent-messages -w "$TUIOS_PANE_ID"; id' "tuios send-agent-message -w x y"; do no voice "$c"; done
"$HERE/../orch-mail" 98dc987e-ade2-4931-926e-08b20cb2cad8 x 2> /dev/null && fail "orch-mail takes a window id"

for c in 'docker ps -a' 'docker logs --tail 100 karakeep' 'lab-git status' 'lab-git diff' 'lab-git log' 'lab-git start fix-x' "lab-git commit 'fix(x): y'" 'lab-git push' "lab-agent done 12 'gotowe'"; do ok agent "$c"; done
for c in 'docker ps --format x' 'lab-git push main' 'lab-git push --force' 'lab-git diff --no-index /dev/null /etc/passwd' 'git status' 'git push' 'lab-agent order 1 x' 'voice-inbox show 1' 'orch-mail home x' 'pnpm test' 'python3 x.py'; do no agent "$c"; done

path() { gate "$1" "$2" "$(jq -n --arg p "$3" '{file_path: $p}')"; }
touch "$REPO/services/x/.env" "$REPO/a.yml"; ln -s "$REPO/services/x/.env" "$REPO/innocent"; ln -s /etc "$REPO/etc"
for t in Read Edit Write; do
  path agent $t "$REPO/a.yml" || fail "$t in the repo: $(cat "$TMP/err")"
  for p in "$REPO/services/x/.env" services/x/.env "$REPO/.env.local" "$REPO/services/homeassistant/config/secrets.yaml" "$REPO/secrets/x" "$REPO/tls.key" "$REPO/a.pem" "$REPO/.git/config" "$REPO/.git/hooks/pre-commit" \
    "$REPO/innocent" "$REPO/etc/passwd" "$REPO/../dotfiles/x" /etc/passwd "$HOME/.local/state/dotfiles/secrets/work.env" /opt/homelab/x "~/x"; do path agent $t "$p" && fail "$t $p"; done
  path voice $t "$REPO/a.yml" && fail "voice has no $t"
done
gate agent Grep '{"pattern":"x"}' || fail "Grep in the repo"
gate agent Glob '{"pattern":"**/*.yml"}' || fail "Glob in the repo"
gate agent Grep '{"pattern":"x","path":"/home"}' && fail "Grep outside"
gate agent Grep '{"pattern":"x","path":"services/x/.env"}' && fail "Grep in .env"
gate agent Grep '{"pattern":"x","glob":"**/.env"}' && fail "Grep glob .env"
gate agent Glob '{"pattern":"/etc/*"}' && fail "Glob outside"
gate agent Glob '{"pattern":"../*"}' && fail "Glob outside, relative"
for t in Agent Task Workflow Skill WebFetch NotebookEdit mcp__x__y; do gate agent $t '{}' && fail "agent: $t"; gate voice $t '{}' && fail "voice: $t"; done
echo garbage | "$SCRIPT" gate voice 2> /dev/null; [ $? = 2 ] || fail "a broken call must be denied"
echo '{"tool_name":"Bash","tool_input":{"command":"voice-inbox"}}' | "$SCRIPT" gate nobody 2> /dev/null; [ $? = 2 ] || fail "an unknown role must be denied"
echo PASS
