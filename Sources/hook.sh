#!/bin/sh
# Claude Code / Codex hook: hook.sh start|stop [codex]. Marks a session active; reads hook JSON on stdin.
# Prints nothing and always exits 0 so it can never block the agent.
umask 077
json=$(tr -d '\n')
json=${json%%\"tool_input\"*}
id=$(printf '%s' "$json" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | tr -cd 'A-Za-z0-9-')
cwd=$(printf '%s' "$json" | sed -n 's/.*"cwd"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
[ -n "$id" ] && [ -n "${HOME:-}" ] || exit 0
[ "${2:-}" = codex ] && id="codex-$id"
dir="$HOME/.double-espresso/active"
case "${1:-}" in
  start) mkdir -p "$dir" && printf '%s\n' "$cwd" > "$dir/$id" ;;
  stop) rm -f "$dir/$id" ;;
esac
exit 0
