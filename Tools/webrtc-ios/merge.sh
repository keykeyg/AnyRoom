#!/usr/bin/env bash
# Adds iPhone slices to ThirdParty/WebRTC/WebRTC.xcframework (which Stratix ships with tvOS slices only),
# using the prebuilt WebRTC from https://github.com/stasel/WebRTC (BSD). Runs on a macOS runner before
# building for iOS; locally, run it once from the repo root. The tvOS slices are kept as they are.
set -euo pipefail
VER="${WEBRTC_IOS_VERSION:-155.0.0}"
M="${VER%%.*}"
XC=ThirdParty/WebRTC/WebRTC.xcframework
if grep -q "<string>ios</string>" "$XC/Info.plist"; then echo "iOS slices already present"; exit 0; fi
T="$(mktemp -d)"
curl -fsSL -o "$T/webrtc.zip" "https://github.com/stasel/WebRTC/releases/download/$VER/WebRTC-M$M.xcframework.zip"
unzip -q "$T/webrtc.zip" -d "$T/src"
SRC="$(find "$T/src" -maxdepth 2 -name WebRTC.xcframework -type d | head -1)"
ls "$SRC"
args=()
for f in "$XC"/tvos-*/WebRTC.framework "$SRC"/ios-arm64/WebRTC.framework; do args+=(-framework "$f"); done
for d in "$SRC"/ios-*-simulator; do args+=(-framework "$d/WebRTC.framework"); done
xcodebuild -create-xcframework "${args[@]}" -output "$T/WebRTC.xcframework"
rm -rf "$XC"
mv "$T/WebRTC.xcframework" "$XC"
plutil -p "$XC/Info.plist" | grep -E "LibraryIdentifier"
