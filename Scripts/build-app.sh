#!/bin/zsh
# Builds Ration.app into .build/.
#
# Signing is ad-hoc, which is fine for local use but has a cost worth knowing:
# macOS keys notification and Mail-automation permissions to the signature, and
# an ad-hoc signature changes on every rebuild, so those permissions can be
# asked for again after each build. Set DEVELOPER_ID to sign with a real
# identity and keep permissions stable:
#
#   DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)" ./Scripts/build-app.sh
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

app="$PWD/.build/Ration.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp .build/release/Ration "$app/Contents/MacOS/Ration"

# Regenerate the icon only when it is missing, so a normal build stays fast.
if [[ ! -f Resources/Ration.icns ]]; then
  print "Resources/Ration.icns missing; generating"
  swift Scripts/make-icon.swift
fi
cp Resources/Ration.icns "$app/Contents/Resources/Ration.icns"

identity="${DEVELOPER_ID:--}"
codesign --force --options runtime --sign "$identity" "$app"
codesign --verify --deep --strict "$app"

version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$app/Contents/Info.plist")
print "Built $app (version $version, signed with ${identity})"
if [[ "$identity" == "-" ]]; then
  print "Note: ad-hoc signature. Distribution needs Developer ID signing + notarization."
fi
