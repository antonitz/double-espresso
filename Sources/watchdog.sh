#!/bin/sh
# Runs as root from a LaunchDaemon: watchdog.sh <heartbeat-path> [max-age=90]
# If lid-close sleep is disabled and the app's heartbeat is stale, turn sleep back on.
# Only stats the heartbeat file; never reads it or runs anything from the user's home.
PMSET="${PMSET:-/usr/bin/pmset}"
[ "$(id -u)" = 0 ] && PMSET=/usr/bin/pmset
hb="${1:-}"
max="${2:-90}"
"$PMSET" -g 2>/dev/null | grep -Eq '^[[:space:]]*SleepDisabled[[:space:]]+1([[:space:]]|$)' || exit 0
mtime=$(stat -f %m "$hb" 2>/dev/null || echo 0)
[ $(( $(date +%s) - mtime )) -gt "$max" ] && "$PMSET" -a disablesleep 0
exit 0
