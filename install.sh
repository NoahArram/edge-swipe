#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
command -v swiftc >/dev/null && xcrun --find swiftc >/dev/null || { echo "Install the Command Line Tools first: xcode-select --install"; exit 1 }
# A stable signing identity keeps permission grants across rebuilds; ad-hoc ("-") works but may not.
if [[ -z ${IDENTITY:-} ]]; then
  security find-identity -v -p codesigning | grep -q "Apple Development" && IDENTITY="Apple Development" || IDENTITY=-
fi
mkdir -p build ~/Applications ~/Library/LaunchAgents
cp test.swift build/main.swift
swiftc -swift-version 5 Gesture.swift build/main.swift -o build/test && build/test
app=build/EdgeSwipe.app/Contents
mkdir -p $app/MacOS
swiftc -O -swift-version 5 Gesture.swift main.swift -o $app/MacOS/EdgeSwipe
cp Info.plist $app/
codesign --force --sign "$IDENTITY" build/EdgeSwipe.app
[[ ${1:-} == --build-only ]] && exit 0
plist=~/Library/LaunchAgents/uk.noaharram.EdgeSwipe.plist
launchctl bootout gui/$UID/uk.noaharram.EdgeSwipe 2>/dev/null || true
rm -rf ~/Applications/EdgeSwipe.app
cp -R build/EdgeSwipe.app ~/Applications/
sed "s|HOME_DIR|$HOME|g" uk.noaharram.EdgeSwipe.plist > $plist
sleep 0.5
launchctl bootstrap gui/$UID $plist
echo "Installed. Allow EdgeSwipe in System Settings > Privacy & Security > Accessibility."
