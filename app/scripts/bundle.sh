#!/bin/bash
# Builds app/build/Tur.app: the release binary, Info.plist, the fonts, an ad-hoc signature. No Xcode needed.
# An argument names another bundle, relative to app/: `bundle.sh build/dev/Tur.app` leaves the copy in use alone.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --build-path .build-app

APP=${1:-build/Tur.app}
FONTS=../docs/mockups/fonts
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build-app/release/Tur "$APP/Contents/MacOS/Tur"
cp "$FONTS"/*.ttf "$FONTS"/OFL-*.txt "$APP/Contents/Resources/"   # the licence travels with the fonts
cp Resources/*.png Resources/Tur.icns "$APP/Contents/Resources/"                     # the character, rendered from the mockups

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleIdentifier</key>
	<string>app.tur.mac</string>
	<key>CFBundleName</key>
	<string>Tur</string>
	<key>CFBundleIconFile</key>
	<string>Tur</string>
	<key>CFBundleExecutable</key>
	<string>Tur</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleShortVersionString</key>
	<string>0.1</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>LSUIElement</key>
	<true/>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
	<key>NSPrincipalClass</key>
	<string>NSApplication</string>
	<key>NSCalendarsFullAccessUsageDescription</key>
	<string>טור מראה את האירועים של היום כדי שיהיה אפשר להתחיל עליהם בלוק. הוא רק קורא את היומן.</string>
	<key>NSRemindersFullAccessUsageDescription</key>
	<string>טור שומר כל פתק כתזכורת ברשימות שלך. הוא לא קורא רשימות אחרות.</string>
</dict>
</plist>
EOF

codesign --force -s - "$APP"
echo "$PWD/$APP"
