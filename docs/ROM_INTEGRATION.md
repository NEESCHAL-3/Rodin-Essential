# AOSP ROM integration

This guide describes source integration for Xiaomi Rodin. Each Android release
and vendor base requires its own complete policy build and enforcing test;
Android 17 compatibility is not established merely by copying this template.
The installed application remains a normal Android app. A
separate init service runs the hardware daemon as root under its own SELinux
domain, so the finished ROM needs no Magisk, KernelSU, root prompt, or root
manager.

The application APK contains the Flutter AOT UI, the Rust NativeActivity
host, and the restricted Android adapter. The integration starts
`rodin_daemon` separately through `android/aosp/rodin_daemon.rc`. Native
transport selection lives in `runtime/host-rust/src/backend_bridge.rs`, and
daemon peer checks live in `runtime/daemon-rust/src/ipc.rs`.

The template targets `/product` and Android's split product/vendor SELinux
policy. It is a source-build integration, not a script for modifying a mounted
dynamic partition on a running phone.

## 1. Choose and retain the APK signing key

The APK is imported with `presigned: true` and `preprocessed: true`, preserving
the verified APK without a Soong rewrite. The same certificate is also used to
assign only this package to the dedicated `rodin_app` SELinux domain. Choose one
ROM-owned signing key and retain it for the full lifetime of this package.

The private key is used only while exporting the bundle. It is never copied to
the bundle or committed to the ROM source tree. The bundle contains only the
public X.509 certificate required by SELinux policy generation.

Android will not install an update signed by a different certificate. If a ROM
previously shipped Rodin Essential with another key, keep that key or plan an
explicit uninstall/data migration. Do not work around Android's signature
check by automatically deleting the user's app data.

For compatibility with the public KernelSU Next/Magisk module, the ROM must
ship the exact public-release signing identity. A ROM-owned/platform key is
not interchangeable with that identity. The module can update a matching
ROM-native installation and share its saved daemon controls; removing the
module restores the ROM APK and init service. Differently signed native
installations require an update from their ROM maintainer instead.

The public signing identity changed at v1.18.4. Its fingerprint is in
`android/package/release-cert.sha256`; do not mistake the old v1.18.3 identity
for the current one. The private release key is not distributed to maintainers.

## 2. Export a self-contained bundle

From the repository root:

```bash
RODIN_KEYSTORE=/absolute/path/rom-app.jks \
RODIN_KEY_ALIAS=rodin-essential \
RODIN_KEYSTORE_PASS='store-password' \
RODIN_KEY_PASS='key-password' \
  ./tools/export-aosp-bundle.sh
```

All four signing variables are forwarded to the normal verified release build.
The export stops if the key is missing, the APK is not signed, a binary is not
ARM64, or the APK contains managed classes outside the approved framework
adapters. In v1.18.5, `RodinActivity` and `BypassTileService` provide predictive
Back and the Quick Settings tile. UI and hardware logic remain Flutter AOT/Rust;
do not remove `classes.dex` or either manifest component from the release APK.

The generated directory has this layout:

```text
RodinEssential-<timestamp>/
├── Android.bp
├── BoardConfigRodinEssential.mk
├── README.md
├── SHA256SUMS
├── SIGNING-CERTIFICATE.txt
├── docs/
│   ├── ROM_INTEGRATION.md
│   └── UNPACKED_ROM_INTEGRATION.md
├── tools/
│   └── prepare-aosp-touch-policy.py
├── prebuilt/
│   ├── RodinEssential.apk
│   ├── RodinEssential.x509.pem
│   ├── rodin_ctl
│   └── rodin_daemon
├── rodin-essential.mk
├── rodin_daemon.rc
└── sepolicy/
    ├── product/
    │   ├── public/
    │   │   └── rodin_daemon.te
    │   └── private/
    │       ├── file_contexts
    │       ├── keys.conf
    │       ├── mac_permissions.xml
    │       ├── rodin_app.te
    │       ├── rodin_daemon.te
    │       └── seapp_contexts
    └── vendor/
        ├── genfs_contexts
        └── rodin_daemon.te
```

Verify the export before staging it:

```bash
cd dist/aosp/RodinEssential-<timestamp>
sha256sum -c SHA256SUMS
openssl x509 -in prebuilt/RodinEssential.x509.pem -noout -fingerprint -sha256
```

## 3. Stage the bundle in the ROM tree

The helper can build, verify, stage, and wire the bundle in one command:

```bash
RODIN_KEYSTORE=/absolute/path/rom-app.jks \
RODIN_KEY_ALIAS=rodin-essential \
RODIN_KEYSTORE_PASS='store-password' \
RODIN_KEY_PASS='key-password' \
  ./tools/integrate-aosp-rom.sh /absolute/path/to/aosp \
    device/xiaomi/rodin/device.mk \
    device/xiaomi/rodin/BoardConfig.mk
```

It creates `vendor/rodin-essential`, refuses to replace an existing directory,
validates that both device-tree files are inside the selected checkout, and
adds each exact include only if missing. Pass only the AOSP root for stage-only
operation. For manual integration, copy the complete exported directory to the
same path.

The automated form adds this product fragment to the selected Rodin product
makefile:

```makefile
$(call inherit-product, vendor/rodin-essential/rodin-essential.mk)
```

It adds this policy fragment to the selected BoardConfig:

```makefile
include vendor/rodin-essential/BoardConfigRodinEssential.mk
```

The resulting modules are installed as follows:

```text
/product/app/RodinEssential/RodinEssential.apk
/product/bin/rodin_daemon
/product/etc/init/rodin_daemon.rc
```

`rodin_ctl` is added through `PRODUCT_PACKAGES_DEBUG`, so it is installed only
on `userdebug` and `eng` builds.

The APK is not platform-signed, privileged, or assigned UID 1000. Preserving its
own certificate is intentional: `keys.conf`, `mac_permissions.xml`, and
`seapp_contexts` bind that certificate and exact package name to `rodin_app`.

## 4. SELinux ownership model

The policy is split by responsibility:

- Product public policy exports the `rodin_daemon` domain and executable type
  so the vendor policy can reference them.
- Product private policy owns the init transition, daemon state labels,
  certificate-bound app domain, system-service access, and private control
  socket rule.
- Vendor policy owns access to Rodin kernel nodes and Xiaomi/MediaTek services.

Production socket access is intentionally limited to:

```text
rodin_app -> rodin_daemon:unix_stream_socket connectto
```

Android assigns the app a per-user MCS category while the init daemon runs at
`s0`. The daemon is therefore an `mlstrustedsubject`; otherwise the platform's
MLS stream-socket constraint rejects the connection even when the type-
enforcement rule above is present. Only the daemon receives this attribute.
The app remains category-isolated, and the explicit `rodin_app` rule remains
the client allowlist.

Do not replace it with an `appdomain` or `untrusted_app` allow. That would let
unrelated applications issue hardware commands. `rodin_ctl` access from the
shell is compiled only for `userdebug` and `eng` builds.

The bundled policy assigns dedicated types only to the generic sysfs paths that
Rodin Essential must write:

```text
/sys/devices/platform/soc/13000000.mali/devfreq/13000000.mali
/sys/devices/platform/13000000.mali/devfreq/13000000.mali
/sys/devices/platform/goodix_ts.0
```

The first two cover the Mali devfreq layouts seen across Rodin vendor bases.
The last path is the Goodix fallback used only when a port omits Xiaomi's touch
AIDL service.

Never grant the coredomain generic `sysfs:file` write access. If the target
device tree already labels one of these exact paths, reconcile the duplicate
`genfscon` entry and grant only that existing dedicated type.

## 5. Validate the target vendor policy

The template matches the labels observed on Rodin's vendor stack, including:

```text
hal_touchfeature_xiaomi_default
vendor_hal_displayfeature_xiaomi_default
hal_touchfeature_xiaomi_service
vendor_hal_displayfeature_xiaomi_service
sysfs_battery_supply
sysfs_blockio
sysfs_devices_block
sysfs_ged
sysfs_mali_power_policy
sysfs_memory
sysfs_therm
sysfs_usb_supply
sysfs_zram
vendor_sysfs_displayfeature
proc_powerhal_cpu_ctrl
proc_touch_boost
proc_tp_file
```

The charging controller writes
`/sys/class/power_supply/battery/constant_charge_current` (with a `bms`
fallback) and `/sys/class/power_supply/usb/sic_mode`. The daemon therefore
needs write access to both `sysfs_battery_supply` and `sysfs_usb_supply`, plus
directory traversal of those supply types and `sysfs_batteryinfo` parents.
The parent grant is `search` only; it does not permit batteryinfo file access.
Missing parent traversal can leave battery readings blank and bypass showing
unsupported despite present kernel nodes. Check resolved paths with `ls -lZ`
and daemon AVCs; adapt only the corresponding types on vendor bases that rename
them. Its
private policy also permits read-only consumption of kernel power-supply
uevents so a fixed profile can be restored after cable reconnect without a
polling loop.

OEM ports can rename policy types while keeping the same kernel path. Inspect
the exact vendor image used by the ROM:

```bash
adb shell ps -AZ | grep -E 'touchfeature|displayfeature'
adb shell ls -lZ \
  /sys/class/devfreq/13000000.mali/governor \
  /sys/class/misc/mali0/device/power_policy \
  /sys/kernel/ged/hal/gpu_boost_level \
  /sys/module/ged/parameters/ged_boost_enable \
  /proc/powerhal_cpu_ctrl/perfserv_freq \
  /proc/touch_boost/enable \
  /proc/tp_fw_version
```

Update only target types that differ on that ROM. Do not make the daemon
permissive, grant generic hardware access, or paste denial-generated policy
without reviewing the path and operation.

### CPU exact-lock policy

CPU frequency ranges require Rodin's `thermal_message/sconfig` and
`thermal_message/cpu_limits` nodes through `sysfs_therm`, plus
`powerhal_cpu_ctrl/perfserv_freq` through `proc_powerhal_cpu_ctrl`. The daemon
uses OEM mode 6 only while a custom CPU range exists and restores the previous
mode after the last reset. Thermal daemons remain running; these permissions
belong only to `rodin_daemon`.

### Native touch policy and required platform review

The preserved native 240/480 Hz implementation uses Xiaomi's touch service and
its private THP timing block through `/proc/<touch-hal-pid>/maps` and `mem`.
The corresponding vendor rules permit process-memory access only to
`hal_touchfeature_xiaomi_default`, including directory traversal. This is
cross-UID access, not just a Binder call. Both Goodix and FocalTech support
depends on the compatible Xiaomi THP stack; a panel name alone is insufficient.

`RODIN_TOUCH_DIRECT_INPUT=1` changes the 1000 Hz output path to direct input
access. It does **not** remove the native 240/480 Hz process-memory dependency.
The output path is not proof of 1000 physical panel scans per second.

Modern stock AOSP neverallows restrict `SYS_PTRACE` and `DAC_OVERRIDE`. Product
and vendor allow rules alone cannot override them. To retain this backend, the
ROM maintainer must explicitly review a platform exception. Preview it from
the Rodin Essential checkout:

```bash
python3 tools/prepare-aosp-touch-policy.py /absolute/path/to/aosp
# Apply only after reviewing the printed diff:
python3 tools/prepare-aosp-touch-policy.py /absolute/path/to/aosp --apply
```

The helper declares `rodin_native_touch_access` in platform public attributes,
excludes that attribute from the SYS_PTRACE capability neverallow, and adds it
to the DAC_OVERRIDE allowlist. Only `rodin_daemon` is assigned the attribute in
the product policy. It preserves the remaining neverallows and refuses unknown
or partially modified rule layouts. It does not modify a compiled OEM policy.
Keep this change in the ROM's platform-policy source and review it again when
rebasing Android. Other target-specific neverallows may still reject the build.

This exception is a deliberate security-policy change and may affect platform
security certification. Passing the repository checks does not establish CTS
or VTS compliance. Do not use `SELINUX_IGNORE_NEVERALLOWS`, `secilc -N`, a
permissive domain, or an existing privileged domain to conceal a failure. A ROM
that cannot accept this exception needs a proper vendor touch-HAL API instead;
the current backend is not a policy-only, universally compliant drop-in.

## 6. Build and policy validation

Run the repository contract check before exporting or updating the template:

```bash
./tools/test-aosp-integration.sh
```

For an additional platform neverallow probe, point it at the target ROM's
compiled platform CIL after the reviewed source exception:

```bash
RODIN_PLAT_SEPOLICY_CIL=/absolute/path/to/plat_sepolicy.cil \
  ./tools/test-aosp-integration.sh
```

The probe requires a clean baseline and checks synthetic types, not the complete
vendor policy. A failing or incomplete baseline is a failure, never a pass.
This probe is not a substitute for building the target device policy. In the
ROM tree, run:

```bash
m RodinEssential rodin_daemon rodin_ctl
m selinux_policy
m sepolicy_tests
m treble_sepolicy_tests
```

Confirm the generated product MAC-permissions file contains the Rodin
certificate mapping and that the APK certificate matches the exported PEM.
Keep ELF dependency checks enabled; do not use `check_elf_files: false` to hide
a mismatched prebuilt.

## 7. State and process lifetime

### v1.18.5 device-tree update

Update the APK and native binaries together with the current policy template.
Per-App Controls adds package-service lookup and a passive foreground event
stream through `read_logd(rodin_daemon)`. Memory DVFS/UFS uses the exact devfreq
labels in `sepolicy/vendor/genfs_contexts`: metadata is read-only, and only
supported `min_freq`/`max_freq` requests are writable. Reconcile labels with
your device tree rather than adding duplicate `genfscon` entries.
Keep the existing `sysfs_dvfsrc_devfreq` RAM parent label. The included vendor
rules preserve MediaTek PowerHAL access to the newly labeled request nodes and
UFS metadata, so labeling Rodin controls does not block the ROM's controller.

Keep the charging parent traversal rules described above. A working IPC link
does not imply that the daemon can traverse the battery node's real sysfs path.
No new privileged-app permission allowlist or platform APK signing is needed
for the tile; retain the signed APK's manifest and framework adapter.

At `post-fs-data`, init creates and labels:

```text
/data/system/rodin-essential
```

After `sys.boot_completed=1`, init starts `rodin_daemon` and restarts it after
an unexpected exit. The daemon loads its saved state and restores hardware
domains after framework and vendor services settle. Saved touch state follows
the same daemon-owned boot, wake, and live-readback restoration as the other
persisted hardware domains.

The UI process is not the owner of active settings. Swiping it from recents,
force-stopping it, or restarting System UI does not stop the daemon. Normal OTA
updates retain the state file because it lives on `/data`.

An enabled daemon does not mean every hardware override is enabled. OEM touch
and display control leave the ROM in charge until the user selects an override.
Bypass charging requires supported kernel interfaces; unsupported kernels must
not be reported as providing direct power. The charging uevent listener handles
cable changes independently of the UI. The master disable and reset operations
must be tested against captured original values, not assumed fixed defaults.
A data format clears saved user choices; the baked APK and init service remain
but start with new default state.

The public KernelSU/Magisk ZIP can temporarily update a native installation
only when the ROM APK and release APK have the same signing certificate. The
module installs an Android system-app update under `/data`, stops
`rodin_daemon` through init before starting its own supervisor, and uses this
same native state directory. Removing the module rolls the package-manager
update back to the `/product` APK and starts native init again. It never overlays
or rewrites a partition file, and two daemons are never allowed to run together.

Bundles exported with a ROM-owned key can be updated only by that ROM
maintainer. The public module cannot and must not bypass Android's signature
check. ROMs that want public-module update compatibility must ship the exact
release-signed APK and its matching public certificate; the release private key
is not distributed.

## 8. Device verification

On a freshly flashed `userdebug` build:

```bash
adb root
adb shell getenforce
adb shell ls -lZ /product/bin/rodin_daemon
adb shell ps -AZ | grep -E 'rodin_(app|daemon)|rodin_daemon'
adb shell /product/bin/rodin_ctl PING
adb shell /product/bin/rodin_ctl GET snapshot
adb shell dumpsys package io.github.neeschal.rodinessential \
  | grep -E 'userId=|seInfo=|versionCode='
adb shell ls -ldZ /data/system/rodin-essential
```

Expected results:

- SELinux is `Enforcing`.
- App domain is `u:r:rodin_app:s0` with an ordinary `_app` UID.
- Daemon executable type is `u:object_r:rodin_daemon_exec:s0`.
- Daemon domain is `u:r:rodin_daemon:s0` and daemon UID is root.
- Ping returns `OK PONG 13.6`.
- State directory type is `rodin_daemon_data_file`.

Verify the installed APK's framework-only adapter allowlist from this checkout:

```bash
adb pull /product/app/RodinEssential/RodinEssential.apk /tmp/RodinEssential.apk
ANDROID_SDK_ROOT=/absolute/path/to/android-sdk \
  bash tools/check-platform-dex.sh /tmp/RodinEssential.apk
```

Perform a full persistence pass:

1. Apply representative GPU, CPU, UFS, touch, display, charging, and ZRAM
   settings.
2. Compare the UI and `rodin_ctl GET snapshot` with live kernel/vendor readback.
3. Force-stop the package and verify the settings remain active.
4. Reboot, wait for boot completion and the vendor settling window, then verify
   every saved setting again.
5. Repeat critical GPU and touch readback after screen off/on.
6. Review enforcing denials after the complete pass:

```bash
adb shell logcat -b all -d | grep 'avc: denied'
```

The shell control-client rule is absent from a production `user` build. Test
the final user build through the normal application and daemon telemetry.

## 9. Updating or removing the integration

For every update, export and replace the APK, daemon, control client, public
certificate, build files, and policy together. Never mix protocol versions or
certificates from separate exports.

To remove the integration, remove the `PRODUCT_PACKAGES` and BoardConfig include
lines, then delete `vendor/rodin-essential`. A clean ROM build will omit the
components. Retain `/data/system/rodin-essential` for a future reinstall or
remove it only through an explicit user-visible migration.

For porters editing extracted ROM images, use
[Unpacked ROM integration](UNPACKED_ROM_INTEGRATION.md). EROFS is supported by
rebuilding the edited images offline, not by remounting it writable.

Direct writes to a live `/product`, `/system_ext`, or `/odm` partition are not a
supported release method. Dynamic partitions, AVB, snapshots, split SELinux
policy, and OTA slot changes make that installation non-reproducible. Use this
source integration for a rootless ROM or the script-only root module for an
existing rooted ROM.
