#!/bin/bash
# Usage: setup.sh <path to Double Espresso.app>
# Grants the passwordless pmset toggle, adds a login item, launches the app.
set -euo pipefail
APP="$1"

RULE=$(mktemp)
echo "$USER ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1" > "$RULE"
visudo -cf "$RULE" >/dev/null
echo "Installing sudoers rule (allows only 'pmset -a disablesleep 0|1')..."
sudo install -m 440 -o root -g wheel "$RULE" /etc/sudoers.d/double-espresso
rm -f "$RULE"

osascript -e 'tell application "System Events" to delete login item "Double Espresso"' >/dev/null 2>&1 || true
osascript -e "tell application \"System Events\" to make login item at end with properties {path:\"$APP\", hidden:false}" >/dev/null
open "$APP"
echo "Done. Look for the espresso cup in your menu bar."
