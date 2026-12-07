#!/bin/bash
# Installs the simulator build and saves one PNG per line of screens.txt, each drawn in snapshot mode.
set -euo pipefail
udid=$1
cd "$(dirname "$0")/.."
xcrun simctl bootstatus "$udid" -b
xcrun simctl install "$udid" build/Build/Products/Debug-iphonesimulator/Tur.app
mkdir -p screenshots
while read -r screen; do
  [ -n "$screen" ] || continue
  SIMCTL_CHILD_TUR_SNAPSHOT="$screen" xcrun simctl launch "$udid" app.tur.ios -AppleLanguages "(he)" -AppleLocale he_IL
  sleep 4
  xcrun simctl io "$udid" screenshot "screenshots/$screen.png"
  xcrun simctl terminate "$udid" app.tur.ios
done < ci/screens.txt
