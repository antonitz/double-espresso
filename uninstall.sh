#!/bin/bash
# Restores normal lid-close sleep and removes everything install.sh added.
set -uo pipefail

LABEL=io.github.antonitz.double-espresso.watchdog

# Remove our Claude Code hooks first, while an app binary still exists.
BREW_PREFIX=$(brew --prefix 2>/dev/null || true)
for BIN in "$HOME/Applications/Double Espresso.app/Contents/MacOS/DoubleEspresso" \
  ${BREW_PREFIX:+"$BREW_PREFIX/opt/double-espresso/Double Espresso.app/Contents/MacOS/DoubleEspresso"} \
  ${BREW_PREFIX:+"$BREW_PREFIX"/Cellar/double-espresso/*/"Double Espresso.app/Contents/MacOS/DoubleEspresso"}; do
  if [ -x "$BIN" ]; then "$BIN" --remove-hooks || true; break; fi
done

sudo launchctl bootout "system/$LABEL" 2>/dev/null || true
sudo rm -f "/Library/LaunchDaemons/$LABEL.plist" /Library/PrivilegedHelperTools/double-espresso-watchdog
sudo pmset -a disablesleep 0
pkill -x DoubleEspresso
osascript -e 'tell application "System Events" to delete login item "Double Espresso"' >/dev/null 2>&1
rm -rf "$HOME/Applications/Double Espresso.app" "$HOME/.double-espresso"
brew uninstall double-espresso >/dev/null 2>&1 || true
sudo rm -f /etc/sudoers.d/double-espresso
echo "Uninstalled. Closing the lid will sleep your Mac again."
