#!/bin/bash
# Shell tests for Sources/hook.sh and Sources/watchdog.sh
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
A="$T/.double-espresso/active"

cat > "$T/pmset" <<'FAKE'
#!/bin/sh
if [ "$1" = "-g" ]; then printf ' SleepDisabled\t\t%s\n' "$STATE"; else echo "$@" >> "$CALLS"; fi
FAKE
chmod +x "$T/pmset"
export CALLS="$T/calls"

fail() { echo "FAIL $1"; exit 1; }
ok() { echo "ok $1"; }
hook() { printf '%s' "$1" | HOME="$T" sh "$ROOT/Sources/hook.sh" "${@:2}"; }

hook '{"session_id":"abc-123","hook_event_name":"Stop"}' start
[ -f "$A/abc-123" ] || fail hook_start; ok hook_start

hook '{"session_id":"abc-123","cwd":"/Users/x/My Proj"}' start
[ "$(cat "$A/abc-123")" = "/Users/x/My Proj" ] || fail hook_cwd; ok hook_cwd
b1=$(stat -f %B "$A/abc-123"); sleep 1
hook '{"session_id":"abc-123","cwd":"/Users/x/Other"}' start
[ "$(stat -f %B "$A/abc-123")" = "$b1" ] && [ "$(cat "$A/abc-123")" = "/Users/x/Other" ] || fail hook_keeps_birth; ok hook_keeps_birth

hook '{"session_id":"abc-123","hook_event_name":"Stop"}' stop
[ ! -e "$A/abc-123" ] || fail hook_stop; ok hook_stop

hook '{"session_id":"../../evil"}' start
[ -f "$A/evil" ] && [ ! -e "$T/evil" ] && [ "$(ls "$A")" = "evil" ] || fail hook_traversal; ok hook_traversal
rm -f "$A/evil"

hook '{
  "cwd": "/x",
  "session_id": "multi-1"
}' start
[ -f "$A/multi-1" ] || fail hook_multiline; ok hook_multiline
rm -f "$A/multi-1"

hook '{"session_id":"real-1","cwd":"/Users/x/Real","tool_name":"Bash","tool_input":{"command":"x","session_id":"fake-2","cwd":"/Users/x/Fake"}}' start
[ "$(ls "$A")" = "real-1" ] && [ "$(cat "$A/real-1")" = "/Users/x/Real" ] || fail hook_tool_input; ok hook_tool_input
[ "$(stat -f %Lp "$A/real-1")" = 600 ] || fail hook_umask; ok hook_umask
rm -f "$A/real-1"

hook '{"session_id":"cx-1","cwd":"/Users/x/Cx"}' start codex
[ "$(cat "$A/codex-cx-1")" = "/Users/x/Cx" ] && [ ! -e "$A/cx-1" ] || fail hook_codex_start; ok hook_codex_start
hook '{"session_id":"cx-1"}' start
hook '{"session_id":"cx-1"}' stop codex
[ ! -e "$A/codex-cx-1" ] && [ -f "$A/cx-1" ] || fail hook_codex_stop; ok hook_codex_stop
[ -z "$(hook '{"session_id":"cx-1"}' stop codex)" ] || fail hook_silent; ok hook_silent
rm -f "$A/cx-1"

AK="$T/.double-espresso/asks"
hook '{"session_id":"ask-1","cwd":"/Users/x/Ask Proj","hook_event_name":"Notification"}' ask
[ "$(cat "$AK/ask-1")" = "/Users/x/Ask Proj" ] && [ ! -e "$A/ask-1" ] || fail hook_ask; ok hook_ask
hook '{"session_id":"ask-2","cwd":"/Users/x/Cx"}' ask codex
[ "$(cat "$AK/codex-ask-2")" = "/Users/x/Cx" ] || fail hook_ask_codex; ok hook_ask_codex
[ -z "$(hook '{"session_id":"ask-1","cwd":"/x"}' ask)" ] && [ "$(stat -f %Lp "$AK/ask-1")" = 600 ] || fail hook_ask_silent; ok hook_ask_silent
hook '{"session_id":"../../evil","cwd":"/x"}' ask
[ -f "$AK/evil" ] && [ ! -e "$T/evil" ] || fail hook_ask_traversal; ok hook_ask_traversal
rm -rf "$AK"

hook 'not json' start
[ -z "$(ls "$A" 2>/dev/null)" ] || fail hook_garbage; ok hook_garbage

HOME="$T" sh "$ROOT/Sources/hook.sh" start </dev/null || fail hook_empty; ok hook_empty
env -u HOME sh "$ROOT/Sources/hook.sh" start </dev/null || fail hook_nohome; ok hook_nohome

wd() { : > "$CALLS"; STATE=$1 PMSET="$T/pmset" sh "$ROOT/Sources/watchdog.sh" "$T/hb"; }
rm -f "$T/hb"; touch -t "$(date -v-5M +%Y%m%d%H%M.%S)" "$T/hb"
wd 1; grep -q -- '-a disablesleep 0' "$CALLS" || fail wd_stale; ok wd_stale
touch "$T/hb"
wd 1; [ ! -s "$CALLS" ] || fail wd_fresh; ok wd_fresh
touch -t "$(date -v-5M +%Y%m%d%H%M.%S)" "$T/hb"
wd 0; [ ! -s "$CALLS" ] || fail wd_enabled; ok wd_enabled
rm -f "$T/hb"
wd 1; grep -q -- '-a disablesleep 0' "$CALLS" || fail wd_missing; ok wd_missing

mkdir -p "$T/bin"; printf '#!/bin/sh\necho 0\n' > "$T/bin/id"; chmod +x "$T/bin/id"
cat > "$T/spy" <<'SPY'
#!/bin/sh
echo called > "$T/spied"
SPY
chmod +x "$T/spy"; touch "$T/hb"
T="$T" PATH="$T/bin:$PATH" PMSET="$T/spy" sh "$ROOT/Sources/watchdog.sh" "$T/hb"
[ ! -e "$T/spied" ] || fail wd_root_ignores_pmset; ok wd_root_ignores_pmset
