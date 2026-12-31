#!/bin/bash
set -eu
cd "$(dirname "$0")"
output="${BUILD_DIR:-$PWD/build}"
name=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' Info.plist)
executable=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' Info.plist)
app="$output/$name.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources/zh-Hans.lproj" "$contents/Resources/en.lproj"
cp Info.plist "$contents/Info.plist"
cat > "$contents/Resources/zh-Hans.lproj/InfoPlist.strings" <<'EOF'
"CFBundleName" = "项目启动器";
"CFBundleDisplayName" = "项目启动器";
"NSDocumentsFolderUsageDescription" = "在你选择的项目目录运行开发命令并读取本地依赖。";
EOF
cat > "$contents/Resources/en.lproj/InfoPlist.strings" <<'EOF'
"CFBundleName" = "Project Launcher";
"CFBundleDisplayName" = "Project Launcher";
"NSDocumentsFolderUsageDescription" = "Run development commands and read local dependencies in the project directories you choose.";
EOF
swiftc -target "$(uname -m)-apple-macosx14.0" -module-cache-path "$output/ModuleCache" \
    -file-prefix-map "$PWD=." \
    Sources/*.swift -o "$contents/MacOS/$executable"
swiftc -module-cache-path "$output/ModuleCache" Tools/Icon.swift -o "$output/icon-tool"
"$output/icon-tool" "$contents/Resources/AppIcon.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "$app"
