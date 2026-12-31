#!/bin/bash
set -eu
cd "$(dirname "$0")"
output="${BUILD_DIR:-$PWD/build}"
mkdir -p "$output"
swiftc -target "$(uname -m)-apple-macosx14.0" -module-cache-path "$output/ModuleCache" \
    Sources/Localization.swift Sources/Command.swift Sources/Services.swift Sources/ServiceList.swift Sources/Startup.swift Tests/*.swift -o "$output/test-runner"
"$output/test-runner" "$@"
