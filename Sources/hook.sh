#!/bin/sh
# Claude Code hook: hook.sh start|stop. Marks a session active; reads hook JSON on stdin.
# Always exits 0 so it can never block Claude Code.
id=$(tr -d '\n' | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | tr -cd 'A-Za-z0-9-')
[ -n "$id" ] && [ -n "${HOME:-}" ] || exit 0
dir="$HOME/.double-espresso/active"
case "${1:-}" in
  start) mkdir -p "$dir" && touch "$dir/$id" ;;
  stop) rm -f "$dir/$id" ;;
esac
exit 0
