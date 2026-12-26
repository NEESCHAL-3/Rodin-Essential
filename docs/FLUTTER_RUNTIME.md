# Flutter runtime pin

Rodin Essential ships its own custom Flutter embedder runtime and does not load
Flutter libraries from the ROM.

The framework engine revision is read from the active Flutter SDK at:

```text
bin/internal/engine.version
```

`tools/build-flutter-engine.sh` compares that value with the engine checkout
before building. A mismatch is a hard failure because the AOT snapshot,
`embedder.h`, and `libflutter_engine.so` must share an ABI revision.

For Flutter 3.44.9, the engine revision is
`5a2a6a42cce67f965cf540fcecf616faca624aa1`. The SDK's framework checkout has
a different HEAD. Prepare a separate checkout at the engine revision and sync
its pinned dependencies with Chromium depot_tools on `PATH`.

```bash
flutter_root="$(dirname "$(dirname "$(readlink -f "$(command -v flutter)")")")"
engine_revision="$(tr -d '[:space:]' < "$flutter_root/bin/internal/engine.version")"
engine_checkout=/absolute/path/to/flutter-engine-checkout
git -C "$flutter_root" fetch https://github.com/flutter/flutter.git "$engine_revision"
git -C "$flutter_root" worktree add --detach "$engine_checkout" "$engine_revision"
test "$(git -C "$engine_checkout" rev-parse HEAD)" = "$engine_revision"
(
  cd "$engine_checkout"
  cp engine/scripts/standard.gclient .gclient
  gclient sync --no-history
)
RODIN_FLUTTER_ENGINE_SRC="$engine_checkout/engine/src" ./tools/build-flutter-engine.sh
```

The repository's custom build compiles the upstream
`flutter/shell/platform/embedder:flutter_engine_library` target for Android
ARM64 with release settings and stages the stripped library from
`out/android_release_arm64/lib.stripped/`. The unstripped library stays in
the engine build tree for debugging. This revision has no Rodin engine source
patch listed in the repository. The engine recipe and native host supply the
custom embedding.

Local engine artifacts are deliberately ignored by Git:

```text
runtime/flutter-engine/prebuilt/android-arm64/libflutter_engine.so
runtime/flutter-engine/prebuilt/android-arm64/icudtl.dat
```

An engine update is complete after rebuilding the APK and checking the
allowlisted DEX, ARM64 loading, and 16 KB alignment. On Rodin hardware, verify
first frame, EGL lifecycle, input, choreographer pacing, foreground and
background transitions, and the backend FFI entry points.
