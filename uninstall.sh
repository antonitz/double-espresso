#!/bin/bash
# Restores normal lid-close sleep and removes everything install.sh added.
set -uo pipefail

LABEL=io.github.antonitz.double-espresso.watchdog

# Remove our Claude Code hooks first, while an app binary still exists.
HOOKS_REMOVED=0
BREW_PREFIX=$(brew --prefix 2>/dev/null || true)
for BIN in "$HOME/Applications/Double Espresso.app/Contents/MacOS/DoubleEspresso" \
  ${BREW_PREFIX:+"$BREW_PREFIX/opt/double-espresso/Double Espresso.app/Contents/MacOS/DoubleEspresso"} \
  ${BREW_PREFIX:+"$BREW_PREFIX"/Cellar/double-espresso/*/"Double Espresso.app/Contents/MacOS/DoubleEspresso"}; do
  if [ -x "$BIN" ] && "$BIN" --remove-hooks; then HOOKS_REMOVED=1; break; fi
done

sudo launchctl bootout "system/$LABEL" 2>/dev/null || true
sudo rm -f "/Library/LaunchDaemons/$LABEL.plist" /Library/PrivilegedHelperTools/double-espresso-watchdog
pkill -x DoubleEspresso
sudo pmset -a disablesleep 0
osascript -e 'tell application "System Events" to delete login item "Double Espresso"' >/dev/null 2>&1
rm -rf "$HOME/Applications/Double Espresso.app" "$HOME/.double-espresso"
brew uninstall double-espresso >/dev/null 2>&1 || true
sudo rm -f /etc/sudoers.d/double-espresso
if [ "$HOOKS_REMOVED" = 0 ] && grep -qs '/.double-espresso/hook.sh' "$HOME/.claude/settings.json"; then
  echo "Claude Code hooks were not removed; delete the Double Espresso entries from ~/.claude/settings.json."
fi
echo "Uninstalled. Closing the lid will sleep your Mac again."
