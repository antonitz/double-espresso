#!/bin/bash
# Builds and installs to ~/Applications, then runs setup.
set -euo pipefail
cd "$(dirname "$0")"

./build.sh

DEST="$HOME/Applications/Double Espresso.app"
mkdir -p "$HOME/Applications"
pkill -x DoubleEspresso 2>/dev/null || true
rm -rf "$DEST"
cp -R "build/Double Espresso.app" "$DEST"

./setup.sh "$DEST"
