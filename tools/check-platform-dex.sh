#!/usr/bin/env bash
set -euo pipefail

SDK="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-$HOME/Android/Sdk}}"
if [ "${1:-}" = "--dex" ]; then
    DEX="${2:?DEX required}"
else
    APK="${1:?APK required}"
    test "$(unzip -Z1 "$APK" | grep -E '(^|/)classes([0-9]*)?\.dex$')" = classes.dex
    DEX="$(mktemp --suffix=.dex)"
    trap 'rm -f -- "$DEX"' EXIT
    unzip -p "$APK" classes.dex > "$DEX"
fi

test "$(wc -c < "$DEX")" -le 98304
DEXDUMP="$(find "$SDK/build-tools" -type f -name dexdump | sort -V | tail -1)"
test -n "$DEXDUMP"
CLASSES="$("$DEXDUMP" "$DEX" | awk -F "'" '/Class descriptor/ {print $2}')"
test -n "$CLASSES"
if printf '%s\n' "$CLASSES" | grep -Ev '^Lio/github/neeschal/rodinessential/(RodinActivity|RodinAudioController|RodinBluetoothPermission|BypassTileService|AudioCompanionService|AudioPresenceObserver|AudioProfileStore|AudioRestoreController|GameMonitorService)(;|\$)'; then
    echo 'Unexpected managed class in platform bridge' >&2
    exit 1
fi
printf '%s\n' "$CLASSES" | grep -qx 'Lio/github/neeschal/rodinessential/RodinActivity;'
printf '%s\n' "$CLASSES" | grep -qx 'Lio/github/neeschal/rodinessential/BypassTileService;'

if [ "${1:-}" = "--dex" ] && [ -n "${3:-}" ]; then
    printf '%s\n' "$CLASSES" > "$3"
fi
echo 'PLATFORM_BRIDGE_DEX=PASS (framework adapters only)'
