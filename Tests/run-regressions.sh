#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_BUILD_DIR=$(mktemp -d "${TMPDIR:-/tmp}/switch-regressions.XXXXXX")
trap 'rm -rf "$TEST_BUILD_DIR"' EXIT
swiftc -module-cache-path "$TEST_BUILD_DIR/module-cache" \
    Sources/Switch/ConfigurationFile.swift \
    Sources/Switch/HotkeyConfig.swift \
    Sources/Switch/HotkeyManager.swift \
    Sources/Switch/SwitchModel.swift \
    Sources/Switch/WindowMRU.swift \
    Sources/Switch/WindowDisplayFilter.swift \
    Sources/Switch/ThumbnailSizing.swift \
    Tests/RegressionSupport.swift Tests/HotkeyRegressions.swift Tests/PerformanceRegressions.swift Tests/Regressions.swift \
    -o "$TEST_BUILD_DIR/regressions"
"$TEST_BUILD_DIR/regressions" "$@"
