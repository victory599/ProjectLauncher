#!/bin/bash
set -eu
cd "$(dirname "$0")"
output="${BUILD_DIR:-$PWD/build}"
name=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' Info.plist)
executable=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' Info.plist)
app="$output/$name.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
cp Info.plist "$contents/Info.plist"
swiftc -target "$(uname -m)-apple-macosx14.0" -module-cache-path "$output/ModuleCache" \
    -file-prefix-map "$PWD=." \
    Sources/*.swift -o "$contents/MacOS/$executable"
swiftc -module-cache-path "$output/ModuleCache" Tools/Icon.swift -o "$output/icon-tool"
"$output/icon-tool" "$contents/Resources/AppIcon.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "$app"
