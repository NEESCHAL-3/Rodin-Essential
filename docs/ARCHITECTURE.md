# Architecture

Rodin Essential separates the visual application from all privileged hardware
operations. The separation is identical in AOSP and root-module deployments; only
the daemon launcher and state directory change.

## Runtime components

```text
Flutter AOT interface
        │ Dart FFI
        ▼
Rust NativeActivity host
        │ authenticated local IPC, protocol 13.6
        ▼
Rust rodin_daemon
        ├── sysfs / procfs / block controls
        ├── Xiaomi touch and display AIDL services
        ├── MediaTek GED and Mali devfreq
        ├── Android SettingsProvider / native palette readback
        └── persistent state, drift guards, and power-supply events
```

### Android package

`android/package/AndroidManifest.xml` declares `.RodinActivity`, a
`NativeActivity` subclass, with `android:hasCode="true"`. The package ships
ARM64 libraries `librodin_essential_host.so`, `libflutter_engine.so`, and
`libapp.so`, plus one restricted `classes.dex`. The platform adapter supplies
activity callbacks, predictive Back, the bypass tile, Bluetooth codec and
companion integration, and the Game Monitor accessibility service. Flutter AOT
renders the app UI. The DEX verifier checks the class allowlist and a 96 KiB cap.

`RodinActivity` retains all JNI-facing method descriptors.
`RodinAudioController` owns the activity's A2DP connection and pending codec
and companion operations. `RodinBluetoothPermission` tracks the main-thread
permission request and the generation read back by Dart. The existing audio
companion service and restore controllers own background restoration.

The APK uses a regular application UID. It has no shared UID, root launcher,
privileged permission allowlist, or direct sysfs write path.

In an AOSP integration, its certificate-bound `rodin_app` domain retains the
standard `untrusted_app_all` base policy. The dedicated label narrows daemon
socket ownership; it does not turn the APK into a privileged or system app.

### Native host

In `runtime/host-rust/src`, `activity.rs` owns the lifetime of the boxed
host state and the NativeActivity callback table. `engine.rs` starts Flutter
and publishes window metrics, settings and lifecycle events. `assets.rs`
handles runtime asset extraction. `egl.rs` owns contexts and surfaces,
`vsync.rs` handles choreographer timing, and `input.rs` owns the looper and
Flutter pointer events. `ffi.rs` and `flutter_layout.rs` contain the Android
and Flutter ABI declarations and layout constants.

`jni_activity.rs`, `back_navigation.rs`, `platform_bridge.rs`, and
`app_metadata.rs` keep Android framework calls close to the C and JNI
entry points. `backend_bridge.rs` manages the IPC client, command queue,
and telemetry cache. Dart reads the cache and queues daemon operations through FFI.

### Flutter interface

`ui/flutter/lib/main.dart` starts the app and hands off to `app/rodin_app.dart`.
The shell owns root paging, detail navigation and Back handling. Appearance,
interaction settings, and reusable rendering components live in
`appearance/`, `interaction/` and `widgets/`. Feature directories own their
views and local presentation state. The shell maps screen IDs to feature
widgets. Features use shared widgets and backend interfaces without importing
the shell. Native calls and snapshot decoding live in `backend/`.

The hardware screens depend on small interfaces in
`backend/feature_backends.dart`. Tests can pass a fake through a screen's
constructor. The production defaults resolve to the same `RodinBackend`
cache, while Audio, Per-App Controls, Game Monitor, and subsystem trials
also use their existing feature-specific adapters. The snapshot builder
receives a read-only feed. Pending controls retain their existing optimistic
feedback and settle from daemon readback.

### Privileged daemon

`runtime/daemon-rust` owns all root-required operations. It validates commands,
writes hardware nodes, calls vendor AIDL services, verifies readback where the
driver exposes it, persists accepted settings, and reasserts settings when a
vendor component rewrites them.

In `runtime/daemon-rust/src`, `ipc.rs` owns transport and peer checks.
`dispatch.rs` owns command parsing, response formatting, and service-gate
acquisition. `service_lifecycle.rs` contains ownership capture and release.
`telemetry.rs` assembles the existing wire snapshot, while `persistence.rs`
owns the state schema, legacy migration, and file commit sequence.
`background.rs` coordinates startup restoration and periodic guards.
The CPU, GPU, touch, display, charging, and memory modules own hardware and
verification logic. `profile.rs` coordinates GPU profile transactions, and
`system_io.rs` supplies shared file readback and bounded process execution.
The existing Per-App, System Colors, touch resampling, and memory clock
modules retain control of their own transactions.

The service gate brackets command dispatch and background operations.
Service transitions take its write side. Hardware operations use the
existing per-domain locks and persist only after the original readback
requirements are met. The modules share the existing process-wide state and
lock order so moving a control does not create a second hardware owner.

Charging profiles use Rodin's kernel FCC and SIC interfaces directly. A
power-supply uevent listener restores a fixed profile after a cable reconnect;
the daemon does not poll or repeatedly overwrite the charger control loop.

The daemon listens on a Linux abstract Unix socket. In an AOSP build, SELinux
allows only the dedicated `rodin_app` domain to connect in production. The
`rodin_ctl` client is allowed only on `userdebug` and `eng` builds.

Unix peers validate Linux credentials with `SO_PEERCRED`: the app accepts only
UID 0, and the daemon accepts only UID 0 or the exact UID Android assigned to
Rodin Essential. Some root-manager SELinux domains block Unix `connectto` in
both directions, so the module also binds a root-privileged IPv4 loopback port.
The app refuses that path unless a neighbouring low-port bind is denied from
its own UID/SELinux sandbox, and the daemon maps the live client tuple through
`/proc/net/tcp` to the package UID before accepting a command. A daemon-initiated
Unix path remains as a compatibility fallback. The root module never patches
SELinux. AOSP builds use the direct path with a certificate-bound dedicated
`rodin_app` domain and do not enable the module-only loopback listener.

## Persistence

The daemon selects its state directory from `RODIN_STATE_DIR`:

- AOSP init service: `/data/system/rodin-essential`
- KernelSU Next or Magisk service: `/data/adb/rodin-essential`
- Development fallback: `/data/adb/rodin-essential`

State updates are transactional. The daemon writes `state.conf.tmp` with mode
0600, synchronizes it, renames it over `state.conf`, and synchronizes the state
directory before replacing its in-memory state. A command cannot report a
durable success if that sequence fails. The daemon loads the file once at
startup, restores the hardware domains it owns after Android boot completes,
and keeps running independently of the application process. Removing the app
from recents or force-stopping it therefore does not stop the active backend
configuration.

Persisted domains include performance profile, GPU bounds/governor/GED/power
policy, CPU governors and ranges, online-core mask, UFS scheduler, touch
profile, display settings, charging, and ZRAM.

System Colors is deliberately separate: Android's per-user SettingsProvider
persists the palette and SystemUI generates the tonal overlays. There is no
palette entry in `state.conf` and no palette reassertion timer. The host caches
its verified result independently of hardware state. See
[System Colors](SYSTEM_COLORS.md) for transactions, compatibility, and policy.

## Touch paths

Rodin Essential first uses Xiaomi's vendor `ITouchFeature` AIDL service, which
abstracts the supported Goodix and FocalTech panels. A Goodix sysfs path is used
only as a fallback on ports that omit the AIDL service.

- 250 mode requests the native 240 Hz timing block.
- 500 mode requests the native 480 Hz timing block.
- 1000 mode keeps the physical source at 480 Hz and emits the v1.18.0 verified
  one-millisecond Android event stream. Root modules prefer the duplicated
  vendor event descriptor and retain the direct-device fallback; ROM-native
  integration uses its dedicated input-device label directly.

The ROM-native 1000 Hz output path uses direct input access under the dedicated
daemon domain. Native 240/480 Hz timing still uses the vendor THP block and
requires scoped `SYS_PTRACE` and `DAC_OVERRIDE` access on the compatible Xiaomi
stack. The template omits `DAC_READ_SEARCH`. See the target platform review in
[ROM integration](ROM_INTEGRATION.md#native-touch-policy-and-required-platform-review).

## Performance ownership

GPU profile changes are isolated transactions: GPU bounds, governor, GED state,
power policy, and the Mali cooling constraint are applied together. CPU
governors, CPU frequency ranges, and CPU core state are controlled independently.
A background guard compares persisted intent with live readback and reapplies
only drifted values owned by each subsystem.

CPU frequency choices come from each policy's live
`scaling_available_frequencies` table, with `stats/time_in_state` as the kernel
compatibility fallback. Range and exact-lock requests are applied atomically,
verified against `scaling_min_freq` and `scaling_max_freq`, and persisted without
changing the policy governor. On Xiaomi Rodin builds, the daemon updates the
same per-policy `thermal_message/cpu_limits` request used by `mi_thermald` and
the three-field `powerhal_cpu_ctrl/perfserv_freq` request before writing
cpufreq. A request is accepted only when the final live range matches. The
interface reports saved targets separately from effective live limits.

Rodin's normal Xiaomi thermal configuration periodically republishes CPU QoS
ceilings, so a reapply timer alone cannot provide a sustained exact lock. Before
the first custom CPU range, the daemon records `thermal_message/sconfig` and
selects the vendor-defined mode `6` (`thermal-nolimits.conf`). This removes the
competing Xiaomi CPU policy while leaving `mi_thermald`, AOSP `thermald`, and the
MediaTek thermal HAL running. The saved mode is restored after the last custom
range is reset. Startup restoration establishes this ownership before applying
cpufreq, and the guard verifies both the mode and each saved range. The kernel's
fresh-boot `sconfig=-1` sentinel is normalized to the default normal mode `0`
before ownership is recorded.

Vendor CPU and platform thermal services remain running in every GPU mode.
Gaming Dynamic and Extreme Beast retain ownership of the Mali cooling constraint
required by their requested GPU policy without stopping those global services.

## Build invariants

Every release must satisfy these checks.

1. One root-level `classes.dex` within the adapter allowlist and size cap.
2. `android:hasCode="true"` and the existing manifest component identities.
3. ARM64-only native payload.
4. 16 KB APK and ELF alignment.
5. Flutter framework and custom engine revision compatibility.
6. Dart FFI lookups resolve to native exports.
7. Ordinary Android application UID and a distinct privileged daemon.
8. A dedicated SELinux daemon domain for AOSP integration.

See [Building and verification](BUILDING.md) for the checks and their prerequisites.
