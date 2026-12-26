#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
UI="$ROOT/ui/flutter"
source "$ROOT/tools/signing.sh"

SDK="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-$HOME/Android/Sdk}}"
PKG="io.github.neeschal.rodinessential"
COMP="$PKG/.RodinActivity"

STAMP="${RODIN_BUILD_STAMP:-$(date +%Y%m%d-%H%M%S)}"
OUT="${RODIN_OUTPUT_DIR:-$ROOT/out/release/$STAMP}"
AOT="$OUT/flutter-aot"
APK="$OUT/Rodin-Essential.apk"
LOG="$OUT/device-logcat.txt"

mkdir -p "$OUT" "$AOT"

echo "===== RODIN ESSENTIAL — NATIVE RELEASE BUILD ====="
echo "root=$ROOT"
echo "output=$OUT"
echo "apk=$APK"

echo
echo "===== 1. FLUTTER ANALYZE ====="
(
    cd "$UI"
    flutter pub get --enforce-lockfile
    flutter analyze --no-pub
)

echo
echo "===== 2. BUILD FLUTTER AOT RELEASE BUNDLE ====="
(
    cd "$UI"
    flutter assemble \
        --output="$AOT" \
        -dTargetPlatform=android-arm64 \
        -dBuildMode=release \
        -dTargetFile=lib/main.dart \
        -dTrackWidgetCreation=false \
        android_aot_bundle_release_android-arm64
)

echo
echo "===== 3. DETECT TOOLCHAINS ====="
BUILD_TOOLS="$(find "$SDK/build-tools" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort -V | tail -1)"
PLATFORM="$(find "$SDK/platforms" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sed -nE 's/^android-([0-9]+)$/\1/p' | sort -n | tail -1)"
NDK_VER="$(find "$SDK/ndk" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort -V | tail -1)"

NDK="$SDK/ndk/$NDK_VER"
LINKER="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android31-clang"
AAPT2="$SDK/build-tools/$BUILD_TOOLS/aapt2"
ZIPALIGN="$SDK/build-tools/$BUILD_TOOLS/zipalign"
APKSIGNER="$SDK/build-tools/$BUILD_TOOLS/apksigner"
ANDROID_JAR="$SDK/platforms/android-$PLATFORM/android.jar"
ENGINE_PREBUILT="$ROOT/runtime/flutter-engine/prebuilt/android-arm64"
ICU="$ENGINE_PREBUILT/icudtl.dat"

for RODIN_TOOL in flutter cargo python3 keytool readelf sha256sum unzip zip; do
    command -v "$RODIN_TOOL" >/dev/null 2>&1 || {
        echo "Missing required tool: $RODIN_TOOL" >&2
        exit 1
    }
done

for RODIN_FILE in "$LINKER" "$AAPT2" "$ZIPALIGN" "$APKSIGNER" "$ANDROID_JAR" \
    "$ENGINE_PREBUILT/libflutter_engine.so" "$ICU"; do
    [ -f "$RODIN_FILE" ] || {
        echo "Missing build dependency: $RODIN_FILE" >&2
        exit 1
    }
done

echo "BUILD_TOOLS=$BUILD_TOOLS"
echo "PLATFORM=android-$PLATFORM"
echo "NDK=$NDK_VER"

echo
echo "===== 4. BUILD HOST & DAEMON RUST RUNTIME ====="
export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$LINKER"
export CARGO_TARGET_DIR="$OUT/host-cargo"
export RUSTFLAGS="-L native=$ROOT/runtime/flutter-engine/prebuilt/android-arm64 -C link-arg=-Wl,-z,max-page-size=16384"

(
    cd "$ROOT/runtime/host-rust"
    cargo build --locked --release --target aarch64-linux-android
)

(
    cd "$ROOT/runtime/daemon-rust"
    cargo build --locked --release --target aarch64-linux-android
)

HOST_SO="$CARGO_TARGET_DIR/aarch64-linux-android/release/librodin_essential_host.so"
DAEMON_BIN="$CARGO_TARGET_DIR/aarch64-linux-android/release/rodin_daemon"
CTL_BIN="$CARGO_TARGET_DIR/aarch64-linux-android/release/rodin_ctl"

echo
echo "===== 5. PACKAGE ARM64 / 16K APK WITH PLATFORM ADAPTER ====="
STAGE="$OUT/stage"
ASSETS="$STAGE/assets"
LIBS="$STAGE/lib/arm64-v8a"
UNALIGNED="$OUT/unaligned.apk"
ALIGNED="$OUT/aligned.apk"

mkdir -p "$ASSETS/flutter_assets" "$LIBS"

cp -a "$AOT/flutter_assets/." "$ASSETS/flutter_assets/"
find "$AOT/flutter_assets" -type f -printf '%P\n' | LC_ALL=C sort > "$ASSETS/flutter_assets.index"
cp -a "$ICU" "$ASSETS/icudtl.dat"

RODIN_RUNTIME_ASSET_STAMP="$(
    (
        cd "$ASSETS"
        find flutter_assets -type f -print0 \
            | LC_ALL=C sort -z \
            | xargs -0 sha256sum
        sha256sum icudtl.dat
    ) | sha256sum | awk '{print $1}'
)"
printf '%s\n' "$RODIN_RUNTIME_ASSET_STAMP" > "$ASSETS/rodin_runtime.stamp"
echo "RUNTIME_ASSET_STAMP=$RODIN_RUNTIME_ASSET_STAMP"

cp -a "$HOST_SO" "$LIBS/librodin_essential_host.so"
cp -a "$ENGINE_PREBUILT/libflutter_engine.so" "$LIBS/libflutter_engine.so"
cp -a "$AOT/arm64-v8a/app.so" "$LIBS/libapp.so"

"$AAPT2" compile --dir "$ROOT/android/package/res" -o "$STAGE/compiled_res.zip"

"$AAPT2" link \
    -o "$UNALIGNED" \
    -I "$ANDROID_JAR" \
    --manifest "$ROOT/android/package/AndroidManifest.xml" \
    -A "$ASSETS" \
    -R "$STAGE/compiled_res.zip" \
    --auto-add-overlay

python3 - "$UNALIGNED" "$LIBS" <<'PY'
from pathlib import Path
from zipfile import ZIP_STORED, ZipFile
import sys

apk = Path(sys.argv[1])
libs = Path(sys.argv[2])

with ZipFile(apk, "a", compression=ZIP_STORED, allowZip64=True) as z:
    for path in sorted(libs.glob("*.so")):
        z.write(path, f"lib/arm64-v8a/{path.name}", compress_type=ZIP_STORED)
PY

ANDROID_SDK_ROOT="$SDK" bash "$ROOT/tools/compile-platform-bridge.sh" "$STAGE"
(cd "$STAGE/platform-dex" && zip -0 "$UNALIGNED" classes.dex >/dev/null)
"$ZIPALIGN" -P 16 -f 4 "$UNALIGNED" "$ALIGNED"

if [ -z "${RODIN_KEYSTORE:-}" ]; then
    RODIN_KEYSTORE="$ROOT/out/signing/rodin-essential-development.jks"
    RODIN_KEY_ALIAS="rodin-essential-development"
    export RODIN_KEYSTORE_PASS="${RODIN_KEYSTORE_PASS:-android}"
    export RODIN_KEY_PASS="${RODIN_KEY_PASS:-$RODIN_KEYSTORE_PASS}"
    (umask 077; mkdir -p "$(dirname "$RODIN_KEYSTORE")")
    if [ ! -f "$RODIN_KEYSTORE" ]; then
        (
        umask 077
        keytool -genkeypair \
            -keystore "$RODIN_KEYSTORE" \
            -storetype JKS \
            -storepass:env RODIN_KEYSTORE_PASS \
            -keypass:env RODIN_KEY_PASS \
            -alias "$RODIN_KEY_ALIAS" \
            -keyalg RSA \
            -keysize 4096 \
            -validity 10000 \
            -dname "CN=Rodin Essential Development,O=Rodin Essential,C=NP" \
            >/dev/null 2>&1
        )
    fi
fi
rodin_load_signing_key
EXPECTED_CERT="$(rodin_key_fingerprint)"

cp -a "$ALIGNED" "$APK"

"$APKSIGNER" sign \
    --ks "$RODIN_KEYSTORE" \
    --ks-key-alias "$RODIN_KEY_ALIAS" \
    --ks-pass env:RODIN_KEYSTORE_PASS \
    --key-pass env:RODIN_KEY_PASS \
    "$APK"

APK_CERT="$(rodin_apk_fingerprint "$APKSIGNER" "$APK")"
rodin_require_fingerprint "$APK_CERT" "$EXPECTED_CERT" "APK and configured signing key do not match"
echo "APK_SIGNATURE=PASS"

echo
echo "===== 6. VERIFY PLATFORM BRIDGE AND 16K ALIGNMENT ====="
unzip -Z1 "$APK" | sort > "$OUT/apk-files.txt"
ANDROID_SDK_ROOT="$SDK" bash "$ROOT/tools/check-platform-dex.sh" "$APK"

"$ZIPALIGN" -c -P 16 -v 4 "$APK" >/dev/null
echo "16K_ZIPALIGN=PASS"

verify_elf_alignment() {
    local RODIN_ELF="$1"
    local RODIN_ALIGNMENT
    local RODIN_LOADS=0

    while read -r RODIN_ALIGNMENT; do
        [ -n "$RODIN_ALIGNMENT" ] || continue
        RODIN_LOADS=$((RODIN_LOADS + 1))
        if [ "$((RODIN_ALIGNMENT))" -lt 16384 ]; then
            echo "16K_ELF_ALIGNMENT=FAIL file=$RODIN_ELF align=$RODIN_ALIGNMENT" >&2
            exit 1
        fi
    done < <(readelf -lW "$RODIN_ELF" | awk '$1 == "LOAD" { print $NF }')

    [ "$RODIN_LOADS" -gt 0 ] || {
        echo "No ELF LOAD segments found: $RODIN_ELF" >&2
        exit 1
    }
}

for RODIN_ELF in \
    "$LIBS/librodin_essential_host.so" \
    "$LIBS/libflutter_engine.so" \
    "$LIBS/libapp.so" \
    "$DAEMON_BIN" \
    "$CTL_BIN"; do
    verify_elf_alignment "$RODIN_ELF"
done
echo "16K_ELF_ALIGNMENT=PASS"

python3 "$ROOT/tools/check-native-exports.py" "$APK"

if [ "${RODIN_BUILD_ONLY:-0}" = "1" ]; then
    echo
    echo "===== BUILD-ONLY SUCCESSFUL! ====="
    echo "APK=$APK"
    echo "DAEMON=$DAEMON_BIN"
    echo "CTL=$CTL_BIN"
    exit 0
fi

echo
echo "===== 7. INSTALL ON CONNECTED PHONE ====="
adb install --no-incremental -r "$APK" || adb install -r "$APK"
if [ -f "$DAEMON_BIN" ]; then
    echo "Updating daemon and ctl binaries on device..."
    adb push "$DAEMON_BIN" /data/local/tmp/rodin_daemon >/dev/null
    adb push "$CTL_BIN" /data/local/tmp/rodin_ctl >/dev/null
    adb push "$ROOT/android/kernelsu-next/service.sh" /data/local/tmp/rodin-service.sh >/dev/null
    adb push "$ROOT/android/kernelsu-next/module.prop" /data/local/tmp/rodin-module.prop >/dev/null
    adb shell "su -c 'if [ -f /data/adb/rodin-essential/watchdog.pid ]; then kill \$(cat /data/adb/rodin-essential/watchdog.pid) 2>/dev/null || true; fi; for p in \$(pidof rodin_daemon) \$(pidof rodin_essentiald); do kill -9 \$p 2>/dev/null || true; done; sleep 0.4; mkdir -p /data/adb/rodin-essential /data/adb/modules/nees_rodin_essential_backend/bin; cp -f /data/local/tmp/rodin_daemon /data/adb/modules/nees_rodin_essential_backend/bin/rodin_daemon; cp -f /data/local/tmp/rodin_ctl /data/adb/modules/nees_rodin_essential_backend/bin/rodin_ctl; cp -f /data/local/tmp/rodin-service.sh /data/adb/modules/nees_rodin_essential_backend/service.sh; cp -f /data/local/tmp/rodin-module.prop /data/adb/modules/nees_rodin_essential_backend/module.prop; touch /data/adb/modules/nees_rodin_essential_backend/skip_mount; chmod 0755 /data/adb/modules/nees_rodin_essential_backend/bin/rodin_daemon /data/adb/modules/nees_rodin_essential_backend/bin/rodin_ctl /data/adb/modules/nees_rodin_essential_backend/service.sh; chmod 0644 /data/adb/modules/nees_rodin_essential_backend/module.prop /data/adb/modules/nees_rodin_essential_backend/skip_mount; chown -R root:root /data/adb/rodin-essential /data/adb/modules/nees_rodin_essential_backend; nohup /data/adb/modules/nees_rodin_essential_backend/service.sh >/dev/null 2>&1 &'" >/dev/null
    sleep 1
fi

echo
echo "===== 8. LAUNCH APP ====="
adb shell am force-stop "$PKG" || true
adb logcat -c || true
adb shell am start -W -n "$COMP"

sleep 3

adb logcat -d -v threadtime > "$LOG" 2>/dev/null || true
adb exec-out screencap -p > "$OUT/screenshot-home.png" 2>/dev/null || true

PID="$(adb shell pidof "$PKG" 2>/dev/null | tr -d '\r' | awk '{print $1}')"
echo "RUNNING_PID=$PID"

echo
echo "===== BUILD & INSTALL SUCCESSFUL! ====="
echo "APK=$APK"
echo "SCREENSHOT=$OUT/screenshot-home.png"
