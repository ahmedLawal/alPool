#!/usr/bin/env bash
# Run the macOS package's Swift Testing suites (macos/Tests); extra arguments go to
# `swift test`, e.g. --filter OverviewMetricsTests.
#
# Command Line Tools only (no Xcode): Swift 6.4's build engine resolves the toolchain
# nondeterministically and then leaves the swift-testing macro plugin out of the test
# compile, so `swift test` fails at random with "plugin for module 'TestingMacros' not
# found" (swiftlang/swift-build#1870, closed upstream 2026-10-23; still happens with
# 6.4.2). Naming the plugin directory makes every run find it. Only for the Command
# Line Tools' own swift: another toolchain's Testing library may not match this plugin.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLT=/Library/Developer/CommandLineTools
TESTING_PLUGINS="$CLT/usr/lib/swift/host/plugins/testing"

# Same SDK choice as build-macos-app.sh: the 27.x command-line SDK lacks the SwiftUI macro plugin.
SDK="${ALPOOL_MACOS_SDK:-}"
if [[ -z "$SDK" && -d "$CLT/SDKs/MacOSX26.5.sdk" ]]; then
  SDK="$CLT/SDKs/MacOSX26.5.sdk"
fi

ARGS=(--package-path "$ROOT/macos")
if [[ -n "$SDK" ]]; then ARGS+=(--sdk "$SDK"); fi

SWIFT_BIN="$(command -v swift)"
if [[ "$SWIFT_BIN" == /usr/bin/swift ]]; then SWIFT_BIN="$(xcrun --find swift 2>/dev/null || true)"; fi
if [[ "$SWIFT_BIN" == "$CLT"/* && -d "$TESTING_PLUGINS" ]]; then
  ARGS+=(-Xswiftc -plugin-path -Xswiftc "$TESTING_PLUGINS")
fi

swift test "${ARGS[@]}" "$@"
