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

The APK signer is a build input. Keep the private keystore and any local
credential configuration outside the checkout. Generate a persistent key for a
new developer identity if you do not already have one.

```bash
keytool -genkeypair -storetype PKCS12 -keystore /path/to/developer.p12 \
    -alias rodin-developer -keyalg RSA -keysize 4096 -validity 10000
```

In a local shell, select the keystore and alias and load the passwords from a
secret store or prompt. Export `RODIN_KEY_PASS` separately if the private key
has a different password from the store. A keystore with a single private key
entry can omit `RODIN_KEY_ALIAS`.

```bash
export RODIN_KEYSTORE=/path/to/developer.p12
export RODIN_KEY_ALIAS=rodin-developer
read -rs -p 'Keystore password: ' RODIN_KEYSTORE_PASS
printf '\n'
export RODIN_KEYSTORE_PASS
RODIN_BUILD_ONLY=1 ./build-and-install.sh
```

The APK build verifies the final signature and compares its single signing
certificate to the SHA-256 fingerprint of the selected keystore certificate.
If no key is configured for a standalone APK build, the script creates and
reuses a key under the ignored `out/signing/` directory. Both distribution lanes
require an explicitly configured persistent key.

Keep the same key for future updates to a package. Android rejects a differently
signed update. The module installer preserves the installed app and its data
on a mismatch. An installation using a new identity requires a clean target
or a separately planned data migration.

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

With the signing environment loaded for the target ROM, export the bundle or
stage it directly into a ROM source tree.

```bash
./tools/export-aosp-bundle.sh
./tools/integrate-aosp-rom.sh /path/to/aosp \
    device/xiaomi/rodin/device.mk \
    device/xiaomi/rodin/BoardConfig.mk
```

The exported APK stays presigned. The exporter compares the APK signer to the
configured key and emits the matching public PEM for the package-scoped SELinux
mapping. See [AOSP ROM integration](ROM_INTEGRATION.md) for the full workflow.

The helper adds the exact product and BoardConfig includes idempotently and
refuses files outside the selected tree. Pass only the AOSP root for stage-only
operation with no device-tree edits.

## KernelSU Next and Magisk module

With your local signing environment loaded, build a developer module.

```bash
./tools/build-kernelsu-next-module.sh --developer
```

The archive name includes `Developer` and the root manager shows
**Rodin Essential (Developer Build)**. The package and module IDs stay the
same, including the daemon's state location. The developer build writes a
separate convenience ZIP and leaves the official output path alone.

The official release command is `./tools/build-kernelsu-next-module.sh` with
no options. It requires the existing official signing key. The builder checks
the configured key and the packaged APK against
`android/package/release-cert.sha256`. This fingerprint belongs to the release
workflow. Developers configure their own keys through the local environment.

Both modes validate module metadata, shell syntax, the authenticated
Unix/loopback IPC contract, the APK certificate, package and version, restricted
DEX, 16 KiB alignment, ARM64 binaries, ELF interpreter, archive contents and
checksums. Both reject SELinux patch payloads and system overlays.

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

ROM-native and root-manager builds can share an update path when their APKs
use the same certificate. For a developer-owned ROM and module, use the same
developer key for both commands.
