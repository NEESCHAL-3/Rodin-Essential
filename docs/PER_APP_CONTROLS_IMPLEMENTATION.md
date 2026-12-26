# Per-App Controls implementation

## User-facing contract

Location: Hubs → Performance → Per-App Controls.

Description: “Set individual touch, refresh rate, CPU and GPU controls for each app.”

Each control starts as **Follow global**. This is different from selecting OEM
adaptive explicitly. Profiles apply only to the foreground app and Android user
that owns them. System apps and third-party apps use the same model.

Global preferences remain the baseline. An app profile borrows selected controls;
it does not rewrite saved global choices. Leaving a profiled app restores that
baseline, including custom GPU and CPU preferences, not an assumed stock profile.

The master switch defaults OFF on a fresh installation. Saving a profile never
turns it on implicitly. Selected controls take precedence while their app is
focused; all unselected controls keep following the global/ROM setup. On exit
or disable, restore the captured global controls and ROM display preferences,
including any existing OEM refresh-rate values. Thermal/display safety limits
are not disabled and an app's rendered FPS is not fabricated.

CPU ranges and governors are separate controls. GPU profiles never own CPU
controls. ZRAM and swap stay global: resetting live swap on app transitions is
not an acceptable per-app operation.

Turning off Per-App Controls preserves its saved profiles but releases active
overrides. Resetting an app removes its profile and releases its controls if
active. Reset all clears profiles and releases overrides. Disabling Rodin
Essential takes priority over every profile.

## Implemented foundation

`runtime/daemon-rust/src/app_controls.rs` contains:

- Versioned, bounded profile configuration and private atomic file replacement.
- Strict package/user identity, input and field validation.
- Capability validation against detected CPU frequency/governor tables and
  supported touch/GPU/refresh modes. No guessed CPU frequencies.
- Independent CPU range, governor and core targets.
- Resumed-app event parsing for Android/vendor event-log formats.
- Ownership transitions that capture originals before writing, deduplicate
  unchanged targets, restore dropped controls and roll back failed application.
- Recovery state that retains originals when restoration fails. It must not be
  shown as an active, successfully applied profile.

`ui/flutter/lib/features/per_app/` owns presentation. `backend/per_app_backend.dart`
owns the native exchange and metadata requests.

`app_runtime.rs` supplies Android adapters, event-driven foreground detection,
serialized transitions and a durable original-value recovery journal. Temporary
overrides are kept out of saved global preferences. The foreground resolver
uses the focused activity summary, not the first floating/resumed window.

## Runtime and UI

- Passive activity-event listening wakes an authoritative foreground query.
  No continuous activity-dump polling or repeated display preference writes.
- Authenticated, bounded IPC owns profile storage and acknowledges runtime state.
- Installed system/third-party apps use native PackageManager labels and actual
  drawable icons through the Rust JNI metadata adapter. Icons are rasterized off the rendering isolate in
  bounded batches and cached across screen visits. System apps start hidden;
  the switch reveals them without deleting profiles or changing controls.
  The complete app list loads progressively as you scroll, with no Show More
  button. Metadata is refreshed on each visit; cached rows appear first.
- Editor controls use detected frequencies, governors and supported refresh modes.
  Mode selection uses animated inline cards, not dropdown menus. CPU frequencies
  use discrete sliders over the detected table; governor selection is separate.
  Taps save immediately, while slider drags preview and save on release. Pending
  changes coalesce to the latest draft, not a backlog of stale selections.
  App-editor navigation uses short fade/offset transitions, respects reduced
  motion, and Back returns to the preserved app list before leaving the section.
- Global writes are rejected only for the controls currently owned by a profile.
- Private `app-profiles.json` stores selections; `app-recovery.json` records
  originals before writes. Recovery runs before applying profiles after restart.
- Refresh restoration preserves original values or their absence, including
  framework replies that describe an unset display mode as `null`.
- Existing numeric `user_refresh_rate` / `miui_refresh_rate` settings are
  captured per namespace and restored exactly. Missing vendor settings are not
  created on other ROMs. The standard Android display-mode/min/peak path remains.
  On detected MIUI refresh configurations, an existing boolean `is_smart_fps`
  setting is temporarily switched out of adaptive mode and restored on exit.
- Foreground transitions get bounded read-only settling checks after activity
  events; pause/stop events also release stale ownership. Identical targets
  still avoid redundant hardware writes. Editors clearly distinguish saved-only,
  disabled and active states; packages without launcher entries are identified.
- The last released CPU override restores the journaled original thermal mode,
  including after daemon restart. Governors remain independently selected.
- ROM policy adds scoped package-service lookup and activity-log reading.
  Existing module daemon startup is reused; no extra privileged UI service.
- Reset per app, reset all, and profile disable restore owned controls.

## Testing

Run the daemon and Flutter suites from [Building and verification](BUILDING.md)
to exercise profile validation, recovery and the editor.

On an authorized Rodin device with an active root-module backend and an empty,
disabled profile store, run `python3 tools/test-per-app-device.py --apply`.
The script creates a temporary Settings profile, exercises foreground
transitions and daemon restart, then removes the profile and disables Per-App
Controls. It requires ADB and privileged access to the module's control client.
