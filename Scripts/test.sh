#!/bin/bash
#
# Runs the unit tests.
#
# Note: with Command Line Tools only (no full Xcode), SwiftPM 6.1 fails to
# add the TestingMacros plugin path to the test target's compile command,
# producing "external macro implementation type ... could not be found".
# Passing the plugin explicitly via -Xswiftc works around it.
# Once Xcode is installed and selected via xcode-select, this flag is
# harmless and can be dropped.
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

PLUGIN="/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"

export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/.macdraw-cache/clang}"
export SWIFTPM_MODULECACHE_OVERRIDE="${SWIFTPM_MODULECACHE_OVERRIDE:-/tmp/.macdraw-cache/swift}"
mkdir -p "$CLANG_MODULE_CACHE_PATH" "$SWIFTPM_MODULECACHE_OVERRIDE"

ARGS=(--disable-sandbox)
if [[ -f "$PLUGIN" ]]; then
    ARGS+=(-Xswiftc -load-plugin-library -Xswiftc "$PLUGIN")
fi

swift test "${ARGS[@]}" "$@"
