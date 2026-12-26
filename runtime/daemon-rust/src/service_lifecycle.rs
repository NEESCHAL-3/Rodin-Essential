//! Capture and release hardware ownership while the caller holds the service gate.

use crate::background::restore_persisted_state;
use crate::charging::{apply_bypass_charging, bypass_charging_path, bypass_charging_state};
use crate::cpu::{
    CPU_FREQ_WRITE_ACK, CPU_WRITE_ACK, MI_THERMAL_CPU_LIMITS, MTK_POWERHAL_CPU_FREQ,
    persisted_cpu_ranges_active, restore_cpu_thermal_mode, write_optional_cpu_control,
};
use crate::display::{
    DISPLAY_APPLY_ACK, DISPLAY_COLOR_STATE, DISPLAY_DOLBY_STATE, DISPLAY_SILKY_STATE,
    DISPLAY_SUNLIGHT_STATE, DISPLAY_TEMP_STATE, DISPLAY_VIDEO_STATE, refresh_display_info,
    reset_expert_display, set_display_color, set_display_temp, set_display_toggle, set_sunlight,
    window_override,
};
use crate::memory::{set_zram_size, zram_get_algorithm, zram_get_disksize_mb};
use crate::persistence::{cleared_device_state, mutate_persisted_state, persisted_state};
use crate::profile::{PERFORMANCE_PROFILE_OK, PERFORMANCE_PROFILE_VERIFIED, PERFORMANCE_STATE};
use crate::system_io::{read_trimmed, run_process_with_timeout};
use crate::touch::{
    TOUCH_APPLY_ACK, TOUCH_INSTANT_RATE, TOUCH_STATE, TOUCH_SUSTAINED_RATE,
    apply_touch_hal_profile, restore_touch_timing,
};
use crate::{
    app_runtime, service_control, subsystem_clocks, system_colors, touch_resampler, vendor_binder,
};
use std::fs;
use std::path::Path;
use std::sync::atomic::Ordering;
use std::time::Duration;

pub(super) fn restore_released_controls() -> Result<(), String> {
    let _restoring = service_control::Restoration::begin();
    let saved = persisted_state()
        .lock()
        .map_err(|_| "settings lock poisoned")?
        .clone();
    let mut errors = Vec::new();
    let mut run = |name: &str, result: Result<(), String>| {
        if let Err(error) = result {
            errors.push(format!("{name}: {error}"));
        }
    };
    // Never leave an adapter charge-pause request behind when control is disabled.
    if bypass_charging_path().is_some()
        && (saved.bypass_charging == 1 || bypass_charging_state() == 1)
    {
        run("bypass", apply_bypass_charging(false));
    }
    run("touch output", touch_resampler::set_target_hz(0));
    if service_control::original("touch.hal").is_some() {
        if vendor_binder::touch_available() {
            run("OEM touch", apply_touch_hal_profile(0));
        }
        if let Some(rate) = service_control::original("touch.thp_rate").and_then(|v| v.as_u64()) {
            // Restore the saved timing, including OEM values outside fixed-rate presets.
            run("touch timing", restore_touch_timing(rate as u16));
        }
    }
    // Release write-only vendor policy requests before restoring readable cpufreq nodes.
    if persisted_cpu_ranges_active(&saved) {
        for policy in [0, 4, 7] {
            run(
                "PowerHAL CPU request",
                write_optional_cpu_control(
                    MTK_POWERHAL_CPU_FREQ,
                    &format!("{policy} -1 -1"),
                    "release",
                ),
            );
            run(
                "thermal CPU request",
                write_optional_cpu_control(
                    MI_THERMAL_CPU_LIMITS,
                    &format!("cpu{policy} -1"),
                    "release",
                ),
            );
        }
        run("CPU thermal mode", restore_cpu_thermal_mode());
    }
    if service_control::original("display.hal").is_some() {
        // The vendor HAL provides setters but no reliable cross-ROM getters.
        // Use its neutral/default modes rather than inventing a captured value.
        if vendor_binder::display_available() {
            run("display defaults", reset_expert_display());
            run("display color", set_display_color(1));
            run("display temperature", set_display_temp(2));
            run("sunlight", set_sunlight(false));
            for (case, state) in [
                (57, &DISPLAY_SILKY_STATE),
                (27, &DISPLAY_VIDEO_STATE),
                (44, &DISPLAY_DOLBY_STATE),
            ] {
                run(
                    "display enhancement",
                    set_display_toggle(case, false, state),
                );
            }
        } else {
            run(
                "display defaults",
                Err("display HAL unavailable; defaults were not verified".into()),
            );
        }
    }
    if let Some(original) = service_control::original("zram.original") {
        let size = original["size"].as_i64().unwrap_or(-1) as i32;
        let algorithm = original["algorithm"].as_str().unwrap_or("");
        if size >= 0
            && !algorithm.is_empty()
            && (zram_get_disksize_mb() != size || zram_get_algorithm() != algorithm)
        {
            let result = mutate_persisted_state(|s| s.zram_algorithm = algorithm.into())
                .and_then(|_| set_zram_size(size));
            run("ZRAM", result);
        }
    }
    // Open the range before restoring either end. A prior exact lock can
    // reject the original minimum when it lies above the current maximum.
    for (path, value) in service_control::originals() {
        if path.ends_with("/scaling_min_freq")
            || (path.contains("/devfreq/") && path.ends_with("/min_freq"))
        {
            if let Some(value) = value.as_str() {
                let max_path = if path.ends_with("/scaling_min_freq") {
                    path.replace("/scaling_min_freq", "/scaling_max_freq")
                } else {
                    path.replace("/min_freq", "/max_freq")
                };
                if let (Ok(minimum), Ok(maximum)) = (
                    value.trim().parse::<i64>(),
                    read_trimmed(&max_path)
                        .and_then(|v| v.parse::<i64>().map_err(|e| e.to_string())),
                ) {
                    if minimum > maximum {
                        run(
                            &max_path,
                            fs::write(&max_path, minimum.to_string()).map_err(|e| e.to_string()),
                        );
                    }
                }
                run(&path, fs::write(&path, value).map_err(|e| e.to_string()));
            }
        }
    }
    let mut original_nodes = service_control::originals();
    // Restore manual core states while core_ctl is still paused, then hand
    // automatic topology management back to the kernel last.
    original_nodes
        .sort_by_key(|(path, _)| path.contains("/core_ctl/") && path.ends_with("/enable"));
    for (path, value) in original_nodes {
        if !(path.starts_with("/sys/") || path.starts_with("/proc/")) {
            continue;
        }
        let Some(value) = value.as_str() else {
            continue;
        };
        run(
            &path,
            (|| {
                fs::write(&path, value).map_err(|e| e.to_string())?;
                let actual = read_trimmed(&path)?;
                if service_control::normalized_original(Path::new(&path), &actual) != value {
                    return Err(format!("readback differs: {actual}"));
                }
                Ok(())
            })(),
        );
    }
    if let Some(original) = service_control::original("window.original") {
        for kind in ["size", "density"] {
            if let Some(value) = original[kind].as_str() {
                run(
                    "display canvas",
                    run_process_with_timeout(
                        "/system/bin/cmd",
                        &["window", kind, value],
                        Duration::from_secs(3),
                    )
                    .and_then(|output| {
                        if output.status.success() {
                            let actual = window_override(kind)?;
                            if actual == value {
                                Ok(())
                            } else {
                                Err(format!(
                                    "{kind} restoration mismatch: expected {value}, actual {actual}"
                                ))
                            }
                        } else {
                            Err(String::from_utf8_lossy(&output.stderr).into())
                        }
                    }),
                );
            }
        }
        refresh_display_info();
    }
    run("system colors", system_colors::restore_original());
    // Restoring helpers must not erase preferences retained by a disable action.
    run(
        "saved preferences",
        mutate_persisted_state(|state| *state = saved),
    );
    if errors.is_empty() {
        Ok(())
    } else {
        Err(format!("restoration incomplete: {}", errors.join(" | ")))
    }
}

fn clear_released_control_status() {
    // These are applied-selection caches, not live hardware measurements.
    // Never leave a released profile looking active after reset or disable.
    for state in [
        &PERFORMANCE_STATE,
        &PERFORMANCE_PROFILE_VERIFIED,
        &PERFORMANCE_PROFILE_OK,
        &TOUCH_STATE,
        &TOUCH_SUSTAINED_RATE,
        &TOUCH_INSTANT_RATE,
        &TOUCH_APPLY_ACK,
        &DISPLAY_COLOR_STATE,
        &DISPLAY_TEMP_STATE,
        &DISPLAY_SUNLIGHT_STATE,
        &DISPLAY_SILKY_STATE,
        &DISPLAY_VIDEO_STATE,
        &DISPLAY_DOLBY_STATE,
        &DISPLAY_APPLY_ACK,
        &CPU_WRITE_ACK,
        &CPU_FREQ_WRITE_ACK,
    ] {
        state.store(-1, Ordering::Release);
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum ServiceTransition {
    Enable,
    Disable,
    Reset,
}

impl ServiceTransition {
    pub(super) fn from_command(command: &str) -> Option<Self> {
        match command {
            "SET service.enabled 1" => Some(Self::Enable),
            "SET service.enabled 0" => Some(Self::Disable),
            "ACTION service.reset" => Some(Self::Reset),
            _ => None,
        }
    }
}

pub(super) fn transition_service(transition: ServiceTransition) -> Result<(), String> {
    if transition != ServiceTransition::Enable {
        subsystem_clocks::restore_all()?;
        app_runtime::release()?;
        if transition == ServiceTransition::Reset {
            app_runtime::reset_all()?;
        }
    }
    if transition == ServiceTransition::Enable {
        system_colors::restore_resume()?;
        service_control::set_release_pending(false)?;
        service_control::set_intent(true, service_control::configured())?;
        restore_persisted_state();
        app_runtime::wake();
        return Ok(());
    }
    // Persist inactive intent first: a process crash/reboot cannot resume guards
    // halfway through release. Original journal/preferences remain for retries.
    if service_control::enabled() {
        system_colors::capture_resume()?;
    }
    service_control::set_release_pending(true)?;
    service_control::set_intent(false, service_control::configured())?;
    restore_released_controls()?;
    clear_released_control_status();
    service_control::set_release_pending(false)?;
    if transition == ServiceTransition::Reset {
        mutate_persisted_state(|state| *state = cleared_device_state())?;
        service_control::set_intent(false, false)?;
        service_control::clear_originals()?;
        service_control::set_intent(true, false)?;
    }
    Ok(())
}
