#!/bin/bash
# Builds, installs to ~/Applications, grants passwordless pmset toggle, adds login item.
set -euo pipefail
cd "$(dirname "$0")"

./build.sh

DEST="$HOME/Applications/Double Espresso.app"
mkdir -p "$HOME/Applications"
pkill -x DoubleEspresso 2>/dev/null || true
rm -rf "$DEST"
cp -R "build/Double Espresso.app" "$DEST"

RULE=$(mktemp)
echo "$USER ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1" > "$RULE"
visudo -cf "$RULE" >/dev/null
echo "Installing sudoers rule (allows only 'pmset -a disablesleep 0|1')..."
sudo install -m 440 -o root -g wheel "$RULE" /etc/sudoers.d/double-espresso
rm -f "$RULE"

osascript -e "tell application \"System Events\" to make login item at end with properties {path:\"$DEST\", hidden:false}" >/dev/null
open "$DEST"
echo "Installed. Look for the moon icon in your menu bar."
