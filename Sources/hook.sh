#!/bin/sh
# Claude Code / Codex hook: hook.sh start|stop|ask|approve [codex]. Marks a session active (ask: asks for a phone alert); reads hook JSON on stdin.
# approve: while you're away and phone approvals are on, waits for your answer from the phone and prints the decision; otherwise acts like ask.
# Prints nothing else and always exits 0 so it can never block the agent.
umask 077
raw=$(cat)
json=$(printf '%s' "$raw" | tr -d '\n')
json=${json%%\"tool_input\"*}
id=$(printf '%s' "$json" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | tr -cd 'A-Za-z0-9-')
cwd=$(printf '%s' "$json" | sed -n 's/.*"cwd"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
[ -n "$id" ] && [ -n "${HOME:-}" ] || exit 0
[ "${2:-}" = codex ] && id="codex-$id"
de="$HOME/.double-espresso"
dir="$de/active"
agent=${2:-claude}
fresh() { hb=$(stat -f %m "$de/heartbeat" 2>/dev/null) && [ $(($(date +%s) - hb)) -lt 30 ]; }
decide() { printf '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"%s"%s}}}\n' "$1" "$2"; exit 0; }
case "${1:-}" in
  start) mkdir -p "$dir" && printf '%s\n' "$cwd" > "$dir/$id" ;;
  stop) rm -f "$dir/$id" ;;
  ask) mkdir -p "$de/asks" && printf '%s\n' "$cwd" > "$de/asks/$id" ;;
  approve)
    if ! { [ -e "$de/away" ] && grep -qw "$agent" "$de/approvals-on" 2>/dev/null && fresh; }; then
      mkdir -p "$de/asks" && printf '%s\n' "$cwd" > "$de/asks/$id"
      exit 0
    fi
    r=$(od -An -tx1 -N16 /dev/urandom | tr -d ' \n')
    case "$r" in *[!0-9a-f]*) exit 0 ;; esac
    [ "${#r}" = 32 ] || exit 0
    [ "$agent" = codex ] && r="codex-$r"
    f="$de/requests/$r"
    trap 'rm -f "$f.tmp" "$f.json" "$f.allow" "$f.deny"' EXIT
    trap 'exit 0' HUP INT TERM
    mkdir -p "$de/requests" && printf '%s' "$raw" > "$f.tmp" && mv "$f.tmp" "$f.json" || exit 0
    n=0
    while [ "$n" -lt "${DE_APPROVE_WAIT:-540}" ] 2>/dev/null; do
      [ -e "$f.allow" ] && decide allow ''
      [ -e "$f.deny" ] && decide deny ',"message":"Denied from your phone."'
      [ -e "$f.json" ] && [ -e "$de/away" ] && fresh || exit 0
      sleep 1
      n=$((n + 1))
    done ;;
esac
exit 0
