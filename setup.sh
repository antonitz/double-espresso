#!/bin/bash
# Usage: setup.sh <path to Double Espresso.app>
# Grants the passwordless pmset toggle, installs the root watchdog, adds a login item, launches the app.
set -euo pipefail
APP="$1"

echo "Installing sudoers rule (allows only 'pmset -a disablesleep 0|1')..."
# Root-owned temp in sudoers.d; the "." in its name makes sudo ignore it until it's validated and moved.
RULE=$(sudo mktemp /etc/sudoers.d/.double-espresso.XXXXXX)
echo "$(id -un) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1" | sudo tee "$RULE" >/dev/null
sudo visudo -cf "$RULE" >/dev/null || { sudo rm -f "$RULE"; exit 1; }
sudo chmod 440 "$RULE"
sudo mv -f "$RULE" /etc/sudoers.d/double-espresso

LABEL=io.github.antonitz.double-espresso.watchdog
HELPER=/Library/PrivilegedHelperTools/double-espresso-watchdog
DAEMON=/Library/LaunchDaemons/$LABEL.plist
HB=$(printf '%s' "$HOME/.double-espresso/heartbeat" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g')
echo "Installing watchdog (turns sleep back on if the app stops running)..."
PLIST=$(sudo mktemp /tmp/double-espresso.XXXXXX)
sudo tee "$PLIST" >/dev/null <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array>
    <string>/bin/sh</string>
    <string>$HELPER</string>
    <string>$HB</string>
    <string>90</string>
  </array>
  <key>StartInterval</key><integer>30</integer>
  <key>RunAtLoad</key><true/>
</dict></plist>
EOF
sudo plutil -lint "$PLIST" >/dev/null || { sudo rm -f "$PLIST"; exit 1; }
[ -d /Library/PrivilegedHelperTools ] || sudo install -d -m 1755 -o root -g wheel /Library/PrivilegedHelperTools
sudo install -m 755 -o root -g wheel "$APP/Contents/Resources/watchdog.sh" "$HELPER"
sudo install -m 644 -o root -g wheel "$PLIST" "$DAEMON"
sudo rm -f "$PLIST"
sudo launchctl bootout "system/$LABEL" 2>/dev/null || true
sudo launchctl bootstrap system "$DAEMON" || { sleep 1; sudo launchctl bootstrap system "$DAEMON"; }

osascript -e 'tell application "System Events" to delete login item "Double Espresso"' >/dev/null 2>&1 || true
osascript -e "tell application \"System Events\" to make login item at end with properties {path:\"$APP\", hidden:false}" >/dev/null
open "$APP"
echo "Done. Look for the espresso cup in your menu bar."
