use crate::charging::{
    CHARGING_BOOT_RESTORE_DONE, apply_charging_profile, maintain_bypass_policy,
    valid_charging_profile, wake_bypass_monitor,
};
#[cfg(target_os = "android")]
use crate::charging::{bypass_monitor_loop, charging_power_supply_event_loop};
use crate::cpu::{
    CPU_FREQ_WRITE_ACK, CPU_THERMAL_MODE_ACK, apply_cluster_freq_controls,
    apply_cluster_freq_controls_unlocked, apply_saved_cpu_mask, cpu_freq_apply_lock,
    ensure_cpu_unrestricted_mode, ensure_cpu_unrestricted_mode_unlocked,
    get_cpu_cluster_live_max_freq, get_cpu_cluster_live_min_freq, live_cpu_mask,
    migrate_legacy_gpu_profile_cpu_state, persisted_cpu_ranges_active, policy_governor,
    restore_cpu_state, restore_cpu_thermal_mode, restore_cpu_thermal_mode_unlocked,
    restore_vendor_cpu_defaults, set_core_ctl_enabled, set_cpu_governor,
};
use crate::display::{
    DISPLAY_APPLY_ACK, DISPLAY_DOLBY_STATE, DISPLAY_SILKY_STATE, DISPLAY_VIDEO_STATE,
    apply_display_color_locked, apply_display_resolution, apply_display_temp_locked,
    display_mode_apply_lock, expert_value_range, refresh_display_info, restore_sunlight,
    screen_is_on, set_display_toggle,
};
use crate::gpu::{
    gaming_dynamic_target_opp, gpu_boost_pipeline_matches, gpu_get_cur_opp_index,
    gpu_get_dvfs_enabled, gpu_get_governor, gpu_get_loading, gpu_get_lowest_opp_index,
    gpu_get_max_freq_mhz, gpu_get_min_freq_mhz, gpu_get_power_policy, gpu_profile_apply_lock,
    gpu_profile_verified, set_gpu_ged_boost, set_gpu_governor, set_gpu_max_freq, set_gpu_min_freq,
    set_gpu_power_policy, set_gpu_uncap,
};
use crate::ipc::{loopback_ipc_loop, reverse_ipc_loop};
use crate::memory::{
    common_ufs_schedulers, io_scheduler, set_io_scheduler, set_zram_algorithm, set_zram_size,
    set_zram_swappiness, ufs_scheduler_paths, zram_get_algorithm, zram_get_disksize_mb,
    zram_get_swappiness,
};
use crate::persistence::{
    PERSISTENCE_LOADED, mutate_persisted_state, persisted_state, save_persisted_state,
};
use crate::profile::{
    PERFORMANCE_PROFILE_OK, PERFORMANCE_PROFILE_VERIFIED, apply_performance_profile,
    arm_or_lock_beast_gpu, profile_uses_ged_boost,
};
use crate::service_lifecycle::restore_released_controls;
use crate::system_io::{list_contains, valid_sysfs_option};
use crate::touch::{
    TOUCH_APPLY_ACK, TOUCH_STATE, apply_touch_profile_locked, touch_profile_apply_lock,
    touch_profile_is_live,
};
use crate::{app_runtime, service_control, subsystem_clocks, touch_resampler, vendor_binder};
use std::sync::atomic::{AtomicI32, Ordering};
use std::time::{Duration, Instant};

pub(super) static KEEPALIVE_APPLY_ACK: AtomicI32 = AtomicI32::new(-1);
pub(super) static KEEPALIVE_APPLY_COUNT: AtomicI32 = AtomicI32::new(0);

fn reassert_runtime_state(force_touch: bool) -> Result<(), String> {
    if !service_control::active() {
        return Ok(());
    }
    // NOTE: Refresh rate is NOT touched here. The system's own
    // DisplayModeDirector / PRIORITY_MIUI_REFRESH_RATE / thermal voter
    // handles refresh rate based on the user's choice in Settings.
    // Overriding it from the daemon caused a tug-of-war that made the
    // display oscillate between 60 Hz and 120 Hz.

    let state = persisted_state()
        .lock()
        .ok()
        .map(|guard| guard.clone())
        .unwrap_or_default();

    let mut attempted = 0i32;
    let mut applied = 0i32;

    if (1..=3).contains(&state.touch) {
        attempted += 1;
        // Serialize with OEM release, then recheck ownership. A wake event
        // queued before the user's selection must not resurrect the old mode.
        let _touch_guard = touch_profile_apply_lock()
            .lock()
            .map_err(|_| "touch profile apply lock poisoned".to_string())?;
        let owned = persisted_state()
            .lock()
            .map_err(|_| "persisted state lock poisoned")?
            .touch
            == state.touch;
        let touch_matches = TOUCH_STATE.load(Ordering::Acquire) == state.touch
            && TOUCH_APPLY_ACK.load(Ordering::Acquire) == 1
            && touch_profile_is_live(state.touch);
        if !owned
            || (!force_touch && touch_matches)
            || apply_touch_profile_locked(state.touch).is_ok()
        {
            applied += 1;
        }
    }

    let ok = attempted > 0 && applied == attempted;

    KEEPALIVE_APPLY_ACK.store(if ok { 1 } else { 0 }, Ordering::Release);

    if ok {
        DISPLAY_APPLY_ACK.store(1, Ordering::Release);
        KEEPALIVE_APPLY_COUNT.fetch_add(1, Ordering::AcqRel);
        Ok(())
    } else {
        Err(format!(
            "runtime persistence verify failed: applied {applied} of {attempted} settings"
        ))
    }
}

pub(super) fn restore_persisted_state() {
    if !service_control::active() {
        return;
    }
    restore_cpu_state();

    let mut state = persisted_state()
        .lock()
        .ok()
        .map(|s| s.clone())
        .unwrap_or_default();

    let legacy_state = state.gpu_profile_cpu_isolated != 1;
    let reset_legacy_cpu = migrate_legacy_gpu_profile_cpu_state(&mut state);
    if legacy_state {
        if let Ok(mut guard) = persisted_state().lock() {
            *guard = state.clone();
        }
        let _ = save_persisted_state(&state);
    }
    if reset_legacy_cpu {
        // Undo only the exact CPU signature written by an older GPU profile.
        // Custom CPU settings that do not match that signature are preserved.
        restore_vendor_cpu_defaults();
    }

    PERSISTENCE_LOADED.store(1, Ordering::Release);

    if state.bypass_charging != 1
        && valid_charging_profile(state.charging)
        && CHARGING_BOOT_RESTORE_DONE
            .compare_exchange(0, 1, Ordering::AcqRel, Ordering::Acquire)
            .is_ok()
    {
        let _ = apply_charging_profile(state.charging);
    }

    if state.bypass_charging == 1 {
        maintain_bypass_policy();
        wake_bypass_monitor();
    }

    if (1..=3).contains(&state.touch) {
        if let Ok(_guard) = touch_profile_apply_lock().lock() {
            let owned = persisted_state()
                .lock()
                .is_ok_and(|s| s.touch == state.touch);
            if owned {
                let _ = apply_touch_profile_locked(state.touch);
            }
        }
    }

    if let Ok(_guard) = display_mode_apply_lock().lock() {
        if (0..=2).contains(&state.display_color)
            && persisted_state()
                .lock()
                .is_ok_and(|s| s.display_color == state.display_color)
        {
            let _ = apply_display_color_locked(state.display_color);
        }
        if (1..=3).contains(&state.display_temp)
            && persisted_state()
                .lock()
                .is_ok_and(|s| s.display_temp == state.display_temp)
        {
            let _ = apply_display_temp_locked(state.display_temp);
        }
    }

    restore_sunlight(&state);
    // A pre-reboot brightness value belongs to the previous Android session.
    // Keep the saved hardware intent, but never resurrect that stale value
    // after the profile restore below replaces the in-memory state.
    state.brightness_prev = -1;

    if matches!(state.silky, 0 | 1) {
        let _ = set_display_toggle(57, state.silky == 1, &DISPLAY_SILKY_STATE);
    }

    if matches!(state.video, 0 | 1) {
        let _ = set_display_toggle(27, state.video == 1, &DISPLAY_VIDEO_STATE);
    }

    if matches!(state.dolby, 0 | 1) {
        let _ = set_display_toggle(44, state.dolby == 1, &DISPLAY_DOLBY_STATE);
    }

    let display_guard = display_mode_apply_lock().lock();
    if display_guard.is_ok()
        && state.display_color == 0
        && persisted_state().lock().is_ok_and(|s| s.display_color == 0)
    {
        if matches!(state.expert_gamut, 1..=3) {
            let _ = vendor_binder::set_display_feature(26, state.expert_gamut, 0);
        }

        for channel in 1..=8 {
            let value = state.expert[(channel - 1) as usize];

            if let Some((min, max)) = expert_value_range(channel)
                && (min..=max).contains(&value)
            {
                let _ = vendor_binder::set_display_feature(26, value, channel);
            }
        }
    }

    drop(display_guard);

    if (0..=3).contains(&state.perf) {
        // GPU profiles are isolated from CPU controls. Preserve the exact
        // persisted selection while restoring the requested Mali state.
        let persisted = state.clone();
        let _ = apply_performance_profile(state.perf);
        // Restore only profile-owned preferences. Replacing the whole old
        // snapshot here could undo a concurrent touch/colour OEM selection.
        let _ = mutate_persisted_state(|current| {
            if current.perf == persisted.perf {
                current.gpu_uncap = persisted.gpu_uncap;
                current.gpu_min_freq_mhz = persisted.gpu_min_freq_mhz;
                current.gpu_max_freq_mhz = persisted.gpu_max_freq_mhz;
                current.gpu_ged_boost = persisted.gpu_ged_boost;
                current.gpu = persisted.gpu.clone();
                current.gpu_governor = persisted.gpu_governor.clone();
                current.gpu_power_policy = persisted.gpu_power_policy.clone();
                current.gpu_profile_cpu_isolated = persisted.gpu_profile_cpu_isolated;
            }
        });
        state = persisted;
    }

    if !state.cpu0.is_empty() {
        let _ = set_cpu_governor(0, &state.cpu0);
    }

    if !state.cpu4.is_empty() {
        let _ = set_cpu_governor(4, &state.cpu4);
    }

    if !state.cpu7.is_empty() {
        let _ = set_cpu_governor(7, &state.cpu7);
    }

    let target_gpu = if !state.gpu_governor.is_empty() {
        &state.gpu_governor
    } else if !state.gpu.is_empty() {
        &state.gpu
    } else {
        ""
    };
    if !target_gpu.is_empty() {
        let _ = set_gpu_governor(target_gpu);
    }

    if !state.io.is_empty() {
        let _ = set_io_scheduler(&state.io);
    }

    if state.zram_swappiness >= 0 && zram_get_swappiness() != state.zram_swappiness {
        let _ = set_zram_swappiness(state.zram_swappiness);
    }

    if !state.zram_algorithm.is_empty() && zram_get_algorithm() != state.zram_algorithm {
        let _ = set_zram_algorithm(&state.zram_algorithm);
    }

    // Changing either compression or disksize resets the live swap device.
    // Repeated late-boot restores must therefore be idempotent: a matching
    // saved ZRAM configuration is left completely untouched.
    if state.zram_size_mb >= 0 && zram_get_disksize_mb() != state.zram_size_mb {
        let _ = set_zram_size(state.zram_size_mb);
    }

    let has_persisted_cpu_ranges = persisted_cpu_ranges_active(&state);
    let cpu_mode_ready = if has_persisted_cpu_ranges {
        ensure_cpu_unrestricted_mode().is_ok()
    } else {
        let _ = restore_cpu_thermal_mode();
        true
    };

    if cpu_mode_ready {
        if state.cpu_min_freq0 > 0 || state.cpu_max_freq0 > 0 {
            let min = if state.cpu_min_freq0 > 0 {
                state.cpu_min_freq0
            } else {
                300
            };
            let max = if state.cpu_max_freq0 > 0 {
                state.cpu_max_freq0
            } else {
                2100
            };
            let _ = apply_cluster_freq_controls(0, min, max);
        }
        if state.cpu_min_freq4 > 0 || state.cpu_max_freq4 > 0 {
            let min = if state.cpu_min_freq4 > 0 {
                state.cpu_min_freq4
            } else {
                400
            };
            let max = if state.cpu_max_freq4 > 0 {
                state.cpu_max_freq4
            } else {
                3000
            };
            let _ = apply_cluster_freq_controls(4, min, max);
        }
        if state.cpu_min_freq7 > 0 || state.cpu_max_freq7 > 0 {
            let min = if state.cpu_min_freq7 > 0 {
                state.cpu_min_freq7
            } else {
                1000
            };
            let max = if state.cpu_max_freq7 > 0 {
                state.cpu_max_freq7
            } else {
                3250
            };
            let _ = apply_cluster_freq_controls(7, min, max);
        }
    } else {
        CPU_FREQ_WRITE_ACK.store(0, Ordering::Release);
    }

    if state.gpu_uncap == 1 {
        let _ = set_gpu_uncap(true);
    } else {
        if !state.gpu_power_policy.is_empty() {
            let _ = set_gpu_power_policy(&state.gpu_power_policy);
        }
        if state.gpu_min_freq_mhz > 0 {
            let _ = set_gpu_min_freq(state.gpu_min_freq_mhz);
        }
        if state.gpu_max_freq_mhz > 0 {
            let _ = set_gpu_max_freq(state.gpu_max_freq_mhz);
        }
        if !state.gpu_governor.is_empty() {
            let _ = set_gpu_governor(&state.gpu_governor);
        }
        if state.gpu_ged_boost >= 0 {
            let _ = set_gpu_ged_boost(state.gpu_ged_boost == 1);
        }
    }

    // Framework CLI clients can be delayed by a vendor system_server during
    // early boot. Restore the direct kernel/HAL controls first so a blocked
    // display transaction cannot prevent CPU, GPU, touch, charging, UFS, or
    // ZRAM persistence from being applied.
    if state.display_width >= 0 && state.display_height >= 0 {
        let _ = apply_display_resolution(
            state.display_width,
            state.display_height,
            state.display_density,
            false,
        );
    }
}

fn late_boot_restore_loop() {
    // Framework and vendor power services can publish defaults after a root
    // module starts. Repeat controls that those services may overwrite across
    // that settling window, including the selected v1.18.0 touch timing
    // profile. Charging is intentionally restored only once: subsequent
    // fixed-profile reapplication is driven by actual charger reconnect
    // events, never by this timer.
    for (attempt, delay_seconds) in [2u64, 4, 8].into_iter().enumerate() {
        std::thread::sleep(Duration::from_secs(delay_seconds));
        let _gate = service_control::GATE.read().expect("service gate poisoned");
        if !service_control::active() {
            continue;
        }
        restore_persisted_state();
        let runtime_result = reassert_runtime_state(true);
        reassert_persisted_governors();
        eprintln!(
            "RODIN_BOOT_RESTORE attempt={} runtime_ack={} runtime_ok={}",
            attempt + 1,
            KEEPALIVE_APPLY_ACK.load(Ordering::Acquire),
            i32::from(runtime_result.is_ok()),
        );
    }
}

fn reassert_persisted_governors() {
    if !service_control::active() {
        return;
    }
    let Ok(_profile_guard) = gpu_profile_apply_lock().try_lock() else {
        return;
    };

    let state = persisted_state()
        .lock()
        .ok()
        .map(|s| s.clone())
        .unwrap_or_default();

    if state.cpu_manual == 1 {
        let desired_mask = (state.cpu_online_mask | 0x01) & 0xFF;
        if live_cpu_mask() != desired_mask {
            let _ = set_core_ctl_enabled(false).and_then(|_| apply_saved_cpu_mask(desired_mask));
        }
    }

    for (policy, desired) in [
        (0, state.cpu0.as_str()),
        (4, state.cpu4.as_str()),
        (7, state.cpu7.as_str()),
    ] {
        if desired.is_empty() {
            continue;
        }

        let actual = policy_governor(policy);

        if actual != desired {
            let available = format!(
                "/sys/devices/system/cpu/cpufreq/policy{policy}/scaling_available_governors"
            );
            if valid_sysfs_option(desired) && list_contains(&available, desired) {
                let _ = set_cpu_governor(policy, desired);
            }
        }
    }

    // Stock mode is owned by MediaTek's power HAL. Tuned profiles use the
    // persisted desired state as their single source of truth, so the guard
    // cannot fight a second hard-coded profile writer.
    if state.perf > 0 {
        let target_gpu = if !state.gpu_governor.is_empty() {
            state.gpu_governor.as_str()
        } else if !state.gpu.is_empty() {
            state.gpu.as_str()
        } else {
            "simple_ondemand"
        };

        if gpu_get_governor() != target_gpu {
            let _ = set_gpu_governor(target_gpu);
        }
        if state.gpu_min_freq_mhz > 0 && gpu_get_min_freq_mhz() != state.gpu_min_freq_mhz {
            let _ = set_gpu_min_freq(state.gpu_min_freq_mhz);
        }
        if state.gpu_max_freq_mhz > 0 && gpu_get_max_freq_mhz() != state.gpu_max_freq_mhz {
            let _ = set_gpu_max_freq(state.gpu_max_freq_mhz);
        }
        if !state.gpu_power_policy.is_empty() && gpu_get_power_policy() != state.gpu_power_policy {
            let _ = set_gpu_power_policy(&state.gpu_power_policy);
        }

        if state.gpu_uncap == 1 {
            // Do not freeze a lower boot OPP. This step leaves DVFS enabled
            // until the live frequency reaches 1300 MHz, then locks it.
            let _ = arm_or_lock_beast_gpu();
        } else if gpu_get_dvfs_enabled() != 1 {
            let _ = service_control::write("/sys/module/ged/parameters/gpu_dvfs_enable", "1");
        }
    }

    // GED boost is profile-owned. Keep all three MediaTek boost flags enabled
    // only for Gaming Dynamic and Extreme Beast, including while Stock is
    // otherwise left under the vendor power HAL.
    let desired_ged_boost = profile_uses_ged_boost(state.perf);
    if state.perf >= 0 && !gpu_boost_pipeline_matches(desired_ged_boost) {
        let _ = set_gpu_ged_boost(desired_ged_boost);
    }

    PERFORMANCE_PROFILE_VERIFIED.store(1, Ordering::Release);
    PERFORMANCE_PROFILE_OK.store(
        if gpu_profile_verified(state.perf) {
            1
        } else {
            0
        },
        Ordering::Release,
    );

    if !state.io.is_empty() && io_scheduler() != state.io {
        let paths = ufs_scheduler_paths();
        if !paths.is_empty()
            && valid_sysfs_option(&state.io)
            && common_ufs_schedulers(&paths).contains(&state.io)
        {
            let _ = set_io_scheduler(&state.io);
        }
    }

    let desired_zram_alg = if !state.zram_algorithm.is_empty() {
        state.zram_algorithm.as_str()
    } else {
        "lz4"
    };
    if !state.zram_algorithm.is_empty() && zram_get_algorithm() != desired_zram_alg {
        let _ = set_zram_algorithm(desired_zram_alg);
    }

    if state.zram_swappiness >= 0 && zram_get_swappiness() != state.zram_swappiness {
        let _ = set_zram_swappiness(state.zram_swappiness);
    }

    if state.zram_size_mb > 0 && zram_get_disksize_mb() != state.zram_size_mb {
        let _ = set_zram_size(state.zram_size_mb);
    }
}

fn cpu_frequency_guard() {
    loop {
        let service_gate = service_control::GATE.read().expect("service gate poisoned");
        if !service_control::active() {
            drop(service_gate);
            service_control::wait_until_active();
            continue;
        }
        let has_saved_range = if let Ok(_guard) = cpu_freq_apply_lock().try_lock() {
            let state = persisted_state()
                .lock()
                .ok()
                .map(|state| state.clone())
                .unwrap_or_default();

            let has_saved_range = persisted_cpu_ranges_active(&state);
            if has_saved_range {
                if ensure_cpu_unrestricted_mode_unlocked().is_ok() {
                    for (policy, min_mhz, max_mhz) in [
                        (0, state.cpu_min_freq0, state.cpu_max_freq0),
                        (4, state.cpu_min_freq4, state.cpu_max_freq4),
                        (7, state.cpu_min_freq7, state.cpu_max_freq7),
                    ] {
                        if min_mhz <= 0 || max_mhz <= 0 {
                            continue;
                        }

                        if get_cpu_cluster_live_min_freq(policy) != min_mhz
                            || get_cpu_cluster_live_max_freq(policy) != max_mhz
                        {
                            let _ = apply_cluster_freq_controls_unlocked(policy, min_mhz, max_mhz);
                        }
                    }
                } else {
                    CPU_FREQ_WRITE_ACK.store(0, Ordering::Release);
                }
            } else if state.cpu_thermal_mode_prev >= 0
                && restore_cpu_thermal_mode_unlocked().is_err()
            {
                CPU_THERMAL_MODE_ACK.store(0, Ordering::Release);
            }

            has_saved_range
        } else {
            // A foreground apply is already in progress. Check again quickly
            // after that transaction releases the shared CPU control lock.
            true
        };

        drop(service_gate);
        std::thread::sleep(Duration::from_millis(if has_saved_range {
            100
        } else {
            500
        }));
    }
}

fn gaming_dynamic_guard() {
    let mut last_written_opp = -1;
    let mut smoothed_load = 0;
    let mut boost_until = Instant::now();

    loop {
        let service_gate = service_control::GATE.read().expect("service gate poisoned");
        if !service_control::active() {
            drop(service_gate);
            service_control::wait_until_active();
            continue;
        }
        let Ok(profile_guard) = gpu_profile_apply_lock().try_lock() else {
            drop(service_gate);
            std::thread::sleep(Duration::from_millis(20));
            continue;
        };

        let profile = persisted_state()
            .lock()
            .ok()
            .map(|state| state.perf)
            .unwrap_or(0);

        let desired_ged_boost = profile_uses_ged_boost(profile);
        if profile >= 0 && !gpu_boost_pipeline_matches(desired_ged_boost) {
            let _ = set_gpu_ged_boost(desired_ged_boost);
        }

        if !desired_ged_boost {
            last_written_opp = -1;
            smoothed_load = 0;
            boost_until = Instant::now();
            drop(profile_guard);
            drop(service_gate);
            std::thread::sleep(Duration::from_millis(100));
            continue;
        }

        // Gaming and Beast own only the Mali cooling device. The vendor thermal
        // services remain running for CPU and platform management while this
        // guard prevents a GPU cooling cap from replacing their 1300 MHz target.
        let _ = service_control::write("/sys/class/thermal/cooling_device3/cur_state", "0");

        if profile == 3 {
            // MediaTek's power HAL can publish its stock OPP 40 target after
            // boot completion. Reassert every Beast-owned node and lock DVFS
            // only after GED confirms that OPP 0 is actually live.
            let _ = arm_or_lock_beast_gpu();
            drop(profile_guard);
            drop(service_gate);
            std::thread::sleep(Duration::from_millis(100));
            continue;
        }

        let load = gpu_get_loading();
        smoothed_load = ((smoothed_load * 3) + load) / 4;
        let now = Instant::now();

        // The MT6899 accepts the generic simple_ondemand governor name but
        // does not drive the MediaTek GED OPP policy from it. GED's custom
        // boost node is an OPP floor (0 = fastest, last = slowest), so use it
        // as the real on-demand actuator while retaining the requested
        // governor and the full unrestricted frequency table.
        if load >= 85 {
            boost_until = now + Duration::from_millis(500);
        }

        let lowest_opp = gpu_get_lowest_opp_index();
        let current_opp = gpu_get_cur_opp_index();
        let target_opp = if now < boost_until {
            0
        } else {
            gaming_dynamic_target_opp(smoothed_load, current_opp, lowest_opp)
        };

        if target_opp != last_written_opp
            && service_control::write(
                "/sys/kernel/ged/hal/custom_boost_gpu_freq",
                target_opp.to_string(),
            )
            .is_ok()
        {
            last_written_opp = target_opp;
        }

        drop(profile_guard);
        drop(service_gate);
        std::thread::sleep(Duration::from_millis(100));
    }
}

fn maintenance_loop() {
    let mut last_guard = Instant::now()
        .checked_sub(Duration::from_secs(10))
        .unwrap_or_else(Instant::now);

    let mut last_screen_check = Instant::now()
        .checked_sub(Duration::from_secs(5))
        .unwrap_or_else(Instant::now);

    let mut last_keepalive = Instant::now()
        .checked_sub(Duration::from_secs(65))
        .unwrap_or_else(Instant::now);

    let mut last_display_refresh = Instant::now()
        .checked_sub(Duration::from_secs(12))
        .unwrap_or_else(Instant::now);

    let mut screen_was_on: Option<bool> = None;

    loop {
        let gate = service_control::GATE.read().expect("service gate poisoned");
        if !service_control::active() {
            drop(gate);
            service_control::wait_until_active();
            continue;
        }

        if last_guard.elapsed() >= Duration::from_millis(500) {
            reassert_persisted_governors();
            last_guard = Instant::now();
        }

        if last_display_refresh.elapsed() >= Duration::from_secs(10) {
            refresh_display_info();
            last_display_refresh = Instant::now();
        }

        if last_screen_check.elapsed() >= Duration::from_secs(3) {
            if let Some(screen_on) = screen_is_on() {
                let woke = screen_was_on == Some(false) && screen_on;

                if woke {
                    std::thread::sleep(Duration::from_millis(300));
                    let _ = reassert_runtime_state(true);
                    last_keepalive = Instant::now();
                } else if screen_on && last_keepalive.elapsed() >= Duration::from_secs(60) {
                    let _ = reassert_runtime_state(false);
                    last_keepalive = Instant::now();
                }

                screen_was_on = Some(screen_on);
            }

            last_screen_check = Instant::now();
        }

        drop(gate);
        std::thread::sleep(Duration::from_millis(1500));
    }
}

pub fn start_background_services() {
    #[cfg(target_os = "android")]
    std::thread::spawn(bypass_monitor_loop);
    if std::env::var("RODIN_REVERSE_IPC").as_deref() == Ok("1") {
        std::thread::spawn(reverse_ipc_loop);
    }
    if std::env::var("RODIN_LOOPBACK_IPC").as_deref() == Ok("1") {
        std::thread::spawn(loopback_ipc_loop);
    }
    let _ = persisted_state();
    subsystem_clocks::start();
    app_runtime::start();
    // The v1.18.0 1000 Hz profile waits for this worker to attach to the
    // TouchFeature event stream, so it must be ready before state restoration.
    touch_resampler::start_background();

    // Start every independent guard before invoking Android framework CLI
    // clients. On some vendor ROMs `wm`/`cmd` can wait indefinitely during
    // early boot; IPC and direct kernel/HAL persistence must remain available
    // even when that framework query is unhealthy.
    std::thread::spawn(late_boot_restore_loop);
    std::thread::spawn(maintenance_loop);
    std::thread::spawn(cpu_frequency_guard);
    std::thread::spawn(gaming_dynamic_guard);
    #[cfg(target_os = "android")]
    std::thread::spawn(charging_power_supply_event_loop);
    std::thread::spawn(|| {
        let _gate = service_control::GATE.read().expect("service gate poisoned");
        if service_control::release_pending() && !service_control::enabled() {
            if restore_released_controls().is_ok() {
                let _ = service_control::set_release_pending(false);
            }
        }
        restore_persisted_state();
    });
    std::thread::spawn(refresh_display_info);
}
