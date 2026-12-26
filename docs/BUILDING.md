# Building and verification

## Host requirements

- Linux x86_64
- Flutter SDK on `PATH` (CI uses Flutter 3.44.9 and Dart 3.12.2)
- A custom Flutter engine build from a dependency-synced checkout at the SDK engine revision
- Rust (CI uses 1.101.0), rustfmt, Clippy, and the `aarch64-linux-android` target
- Android SDK platform 36, build-tools with D8 and dexdump, and NDK r27 or newer
- JDK 17 or newer
- Python 3, `ninja`, `readelf`, `file`, `zip`, and `unzip`

Set `ANDROID_SDK_ROOT` when the SDK is not at `$HOME/Android/Sdk`.

## Prepare Rust and Flutter

```bash
rustup target add aarch64-linux-android
(cd ui/flutter && flutter pub get --enforce-lockfile)
```

The custom embedder uses the framework's pinned engine revision. Prepare the
dependency-synced engine checkout using the
[Flutter runtime instructions](FLUTTER_RUNTIME.md), then build from its
`engine/src` directory.

```bash
RODIN_FLUTTER_ENGINE_SRC=/absolute/path/to/engine/src \
  ./tools/build-flutter-engine.sh
```

The script installs ignored local artifacts at:

```text
runtime/flutter-engine/prebuilt/android-arm64/libflutter_engine.so
runtime/flutter-engine/prebuilt/android-arm64/icudtl.dat
```

## Build the application and daemon

```bash
RODIN_BUILD_ONLY=1 ./build-and-install.sh
```

The output directory contains:

```text
Rodin-Essential.apk
host-cargo/aarch64-linux-android/release/rodin_daemon
host-cargo/aarch64-linux-android/release/rodin_ctl
apk-files.txt
```

Without `RODIN_BUILD_ONLY=1`, the script installs the APK on the connected
device and updates the development root-module backend. ROM release automation
should always use build-only mode or `tools/export-aosp-bundle.sh`.

## Signing

An omitted `RODIN_KEYSTORE` creates a stable local development key at
`out/signing/rodin-essential-development.jks`. The ignored key is generated
once and reused so repeated local builds remain update-compatible. Nothing
under `android/package` contains private signing material.

Supply release credentials through environment variables:

```bash
RODIN_KEYSTORE=/absolute/path/release.jks \
RODIN_KEY_ALIAS=release \
RODIN_KEYSTORE_PASS='store-password' \
RODIN_KEY_PASS='key-password' \
RODIN_BUILD_ONLY=1 ./build-and-install.sh
```

AOSP exports require an explicit persistent key. The imported APK remains
presigned with that certificate, and the exported public PEM binds its exact
package name to the dedicated `rodin_app` domain. The private key remains with
the ROM maintainer.

## Local checks

Start with the host checks used by [CI](../.github/workflows/checks.yml).
These jobs require the SDKs for their own language. The Java job also uses
Android SDK platform 36 and build-tools 36.0.0.

```bash
cargo fmt --all --check
cargo fmt --manifest-path tools/system-colors-host-tests/Cargo.toml --check
cargo clippy --locked --workspace --all-targets
cargo test --locked -p rodin-essential-daemon
cargo test --locked --manifest-path tools/system-colors-host-tests/Cargo.toml
cargo check --locked --workspace --all-targets --target aarch64-linux-android
(cd ui/flutter && flutter pub get --enforce-lockfile)
(cd ui/flutter && dart format --output=none --set-exit-if-changed lib test)
(cd ui/flutter && flutter analyze --no-pub && flutter test --no-pub)
git ls-files -z '*.sh' | xargs -0 -r -n 1 bash -n
bash tools/test-release-sync.sh
bash tools/test-kernelsu-watchdog-lock.sh
bash tools/test-root-module-contract.sh
bash tools/test-aosp-integration.sh
python3 -m unittest discover -s tools/tests -v
bash tools/compile-platform-bridge.sh out/platform-check
git diff --check
```

Clippy reports existing lint findings for review. The daemon's host tests run
against Linux fixtures. The standalone Cargo harness exercises host cache and
tile logic without linking Android libraries. The ARM64 check type-checks the
target-specific Rust code using the Rust target libraries. Building the host
shared library additionally requires the NDK and the custom Flutter engine.

Keep changes focused on a feature or runtime owner. When moving a widget,
preserve its inputs and use the existing widget tests to verify layout and
interaction. Use the interfaces in `ui/flutter/lib/backend/feature_backends.dart`
to supply feature-specific test doubles. Keep Dart native bindings, Rust host
exports, and Java JNI descriptors in sync if a change spans those layers.
When moving a daemon write, trace its gate and per-domain lock
through command handling, restore and background policy. Update any source
contracts that name the moved file. Run build-only packaging before asking for
device verification.

Full APK packaging uses the NDK, the engine and ICU artifacts, and a signing
key. AOSP policy validation additionally uses the target ROM's policy with
`RODIN_PLAT_SEPOLICY_CIL`. Device-only checks cover startup, rendering, input,
Bluetooth, daemon control and real readback. Run them on a supported Rodin
with the intended deployment mode. See [AOSP ROM integration](ROM_INTEGRATION.md).

Build verification additionally checks:

- Exactly one `classes.dex` contains the allowlisted platform classes within 96 KiB.
- APK signature verification succeeds.
- ZIP entries satisfy 16 KB page alignment.
- Every native ELF LOAD segment has at least 16 KB alignment.
- The APK's ARM64 host library defines each Dart FFI lookup, JNI entry point
  and the NativeActivity entry point in its dynamic symbol table.
- Daemon and control binaries target ARM64 Android.
- The packaged runtime stamp covers every Flutter asset and `icudtl.dat`, so
  application updates cannot reuse an incompatible extraction cache.

## AOSP export

```bash
RODIN_KEYSTORE=/absolute/path/rom-app.jks \
RODIN_KEY_ALIAS=rodin-essential \
RODIN_KEYSTORE_PASS='store-password' \
RODIN_KEY_PASS='key-password' \
  ./tools/export-aosp-bundle.sh
```

The export fails rather than replacing an existing destination. Pass a new
absolute or relative destination as its first argument when required.

To build, stage, and wire the integration directly in an AOSP checkout:

```bash
RODIN_KEYSTORE=/absolute/path/rom-app.jks \
RODIN_KEY_ALIAS=rodin-essential \
RODIN_KEYSTORE_PASS='store-password' \
RODIN_KEY_PASS='key-password' \
  ./tools/integrate-aosp-rom.sh /absolute/path/to/aosp \
    device/xiaomi/rodin/device.mk \
    device/xiaomi/rodin/BoardConfig.mk
```

The helper adds the exact product and BoardConfig includes idempotently and
refuses files outside the selected tree. Pass only the AOSP root for stage-only
operation with no device-tree edits.

## KernelSU Next and Magisk module

```bash
RODIN_KEYSTORE=/absolute/path/release.jks \
RODIN_KEY_ALIAS=release \
RODIN_KEYSTORE_PASS='store-password' \
RODIN_KEY_PASS='key-password' \
  ./tools/build-kernelsu-next-module.sh
```

This builds the application and daemon together, then creates one ZIP for
KernelSU Next Manager and the Magisk app. The build validates module metadata,
shell syntax, the authenticated Unix/loopback IPC contract, the official APK signing
certificate, package, version, platform DEX and 16 KB alignment, ARM64 daemon binaries,
Android dynamic linker, archive contents, and checksum. It also rejects any
SELinux patch payload or system overlay in the resulting ZIP.

The module installs the bundled APK through Android's package manager as a
normal user application. It does not mount an APK into a system partition, so
KernelSU does not need a metamodule. Policies that block cross-domain Unix
sockets use the root-privileged localhost fallback, whose accepted client is
mapped to the installed package UID through the kernel TCP table. The module
neither patches live SELinux policy nor converts the APK into a privileged
application. A policy that already permits the direct connection may use it.
Installation from recovery is not supported.

On a ROM with native Rodin Essential integration, the module becomes an update
layer only when Android accepts the bundled APK as a signature-compatible
system-app update. At boot it stops the native init service, shares the native
state directory, and then starts the module daemon. Module removal uses
Android's targeted `uninstall-system-updates` command and restarts native init.
No partition file is replaced. Cross-signature native updates remain rejected
because bypassing Android's package identity would either fail package scanning
or require destructive app removal.

The builder requires a persistent `RODIN_KEYSTORE`; it never creates a
disposable module signing identity. Reuse the same key for all published module
versions so Android can update the bundled application without removing user
data. For the one signing-identity reset, the module installer first attempts a
normal update. If Android reports `INSTALL_FAILED_UPDATE_INCOMPATIBLE` for a
user-installed copy, it removes that package and installs the bundled APK while
leaving `/data/adb/rodin-essential` untouched. This resets application-local
preferences once. A cross-signed ROM-native system package is still rejected;
only its ROM maintainer can replace it safely.

Version 1.18.4 introduces the replacement signing identity. Its public fingerprint
is recorded in `android/package/release-cert.sha256`. Keep the corresponding
private keystore outside the repository and retain it for subsequent releases.
The certificate subject retains its original development name; the fingerprint,
not that display name, determines Android update compatibility.
