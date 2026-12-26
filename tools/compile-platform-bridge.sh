#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:?output directory required}"
SDK="${ANDROID_SDK_ROOT:?Android SDK required}"
TOOLS="$(find "$SDK/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)"
mkdir -p "$OUT/platform-classes" "$OUT/platform-dex"
mapfile -d '' SOURCES < <(find "$ROOT/android/platform" -name '*.java' -print0)
javac --release 8 -classpath "$SDK/platforms/android-36/android.jar" -d "$OUT/platform-classes" "${SOURCES[@]}"
mapfile -d '' CLASSES < <(find "$OUT/platform-classes" -name '*.class' -print0)
java -cp "$TOOLS/lib/d8.jar" com.android.tools.r8.D8 --release --min-api 31 --lib "$SDK/platforms/android-36/android.jar" --output "$OUT/platform-dex" "${CLASSES[@]}"
bash "$ROOT/tools/check-platform-dex.sh" --dex \
    "$OUT/platform-dex/classes.dex" "$OUT/platform-dex/classes.txt"
