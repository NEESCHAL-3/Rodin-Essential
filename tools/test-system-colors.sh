#!/usr/bin/env bash
set -euo pipefail

RODIN_PALETTE_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cargo test --locked --manifest-path "$RODIN_PALETTE_ROOT/Cargo.toml" \
    -p rodin-essential-daemon system_colors::tests
cargo test --locked --manifest-path "$RODIN_PALETTE_ROOT/tools/system-colors-host-tests/Cargo.toml"

cd "$RODIN_PALETTE_ROOT/ui/flutter"
flutter test test/system_colors_test.dart test/system_colors_preview_test.dart \
    test/system_colors_monitor_test.dart test/backend_connection_test.dart
