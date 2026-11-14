#!/bin/bash
# Restores normal lid-close sleep and removes everything install.sh added.
set -uo pipefail

sudo pmset -a disablesleep 0
pkill -x DoubleEspresso
osascript -e 'tell application "System Events" to delete login item "Double Espresso"' >/dev/null 2>&1
rm -rf "$HOME/Applications/Double Espresso.app"
brew uninstall double-espresso >/dev/null 2>&1 || true
sudo rm -f /etc/sudoers.d/double-espresso
echo "Uninstalled. Closing the lid will sleep your Mac again."
