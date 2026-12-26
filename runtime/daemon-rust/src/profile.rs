use crate::gpu::{
    gpu_get_cur_freq_mhz, gpu_get_dvfs_enabled, gpu_get_ged_boost, gpu_get_governor,
    gpu_get_max_freq_mhz, gpu_get_min_freq_mhz, gpu_get_power_policy, gpu_profile_apply_lock,
    gpu_profile_configured, gpu_profile_verified, gpu_write_file, set_gpu_ged_boost,
};
use crate::persistence::mutate_persisted_state;
use crate::service_control;
use std::sync::atomic::{AtomicI32, Ordering};
use std::time::Duration;

pub(super) static PERFORMANCE_STATE: AtomicI32 = AtomicI32::new(-1);

pub(super) fn clear_gpu_cooling_cap() {
    let _ = service_control::write("/sys/class/thermal/cooling_device3/cur_state", "0");
}

pub(super) fn profile_uses_ged_boost(profile: i32) -> bool {
    matches!(profile, 1 | 3)
}

fn write_beast_gpu_constraints() {
    let _ = service_control::write("/sys/class/misc/mali0/device/power_policy", "always_on");
    let _ = service_control::write("/sys/kernel/ged/hal/gpu_boost_level", "2");
    let _ = service_control::write("/sys/module/ged/parameters/ged_boost_enable", "1");
    let _ = service_control::write("/sys/module/ged/parameters/boost_gpu_enable", "1");
    let _ = service_control::write("/sys/module/ged/parameters/ged_smart_boost", "1");
    let _ = service_control::write("/sys/kernel/ged/hal/custom_upbound_gpu_freq", "0");
    let _ = service_control::write("/sys/kernel/ged/hal/custom_boost_gpu_freq", "0");
    let _ = service_control::write("/sys/module/ged/parameters/gpu_bottom_freq", "1300000");
    let _ = service_control::write("/sys/module/ged/parameters/gpu_cust_boost_freq", "1300000");
    let _ = service_control::write(
        "/sys/module/ged/parameters/gpu_cust_upbound_freq",
        "1300000",
    );
    let _ = gpu_write_file(
        "/sys/class/devfreq/13000000.mali/max_freq",
        "/sys/class/misc/mali0/device/devfreq/13000000.mali/max_freq",
        "1300000000",
    );
    let _ = gpu_write_file(
        "/sys/class/devfreq/13000000.mali/min_freq",
        "/sys/class/misc/mali0/device/devfreq/13000000.mali/min_freq",
        "1300000000",
    );
    let _ = gpu_write_file(
        "/sys/class/devfreq/13000000.mali/governor",
        "/sys/class/misc/mali0/device/devfreq/13000000.mali/governor",
        "performance",
    );
}

// Beast must never disable DVFS while the GPU is still running a previous
// OPP. This is especially important during boot: the MediaTek power service
// can publish its stock OPP 40 target after sys.boot_completed, and freezing
// DVFS at that point leaves the GPU stuck below 1300 MHz until the UI submits
// another profile command. Keep DVFS enabled while arming OPP 0, and disable
// it only after the live GED frequency confirms 1300 MHz.
pub(super) fn arm_or_lock_beast_gpu() -> bool {
    write_beast_gpu_constraints();

    if gpu_get_cur_freq_mhz() != 1300 {
        let _ = service_control::write("/sys/module/ged/parameters/gpu_dvfs_enable", "1");
        let _ = service_control::write("/sys/kernel/ged/hal/custom_boost_gpu_freq", "0");
        return false;
    }

    let _ = service_control::write("/sys/module/ged/parameters/gpu_dvfs_enable", "0");
    gpu_get_cur_freq_mhz() == 1300 && gpu_get_dvfs_enabled() == 0
}

pub(super) fn settle_beast_gpu_lock(attempts: usize, delay: Duration) -> bool {
    let _ = service_control::write("/sys/module/ged/parameters/gpu_dvfs_enable", "1");

    for _ in 0..attempts {
        if arm_or_lock_beast_gpu() {
            return true;
        }
        std::thread::sleep(delay);
    }

    // Leaving DVFS enabled is intentional. The background guard will lock it
    // as soon as the GPU becomes active and GED reports OPP 0; disabling it
    // here would preserve whichever lower boot OPP happened to be current.
    let _ = service_control::write("/sys/module/ged/parameters/gpu_dvfs_enable", "1");
    false
}

pub fn enforce_performance_profile(profile: i32) -> bool {
    if matches!(profile, 1 | 3) {
        clear_gpu_cooling_cap();
    }

    match profile {
        3 => {
            // Extreme Beast: fixed 1300 MHz OPP with the GPU cooling cap
            // explicitly disabled for this unrestricted profile.
            let _ = settle_beast_gpu_lock(60, Duration::from_millis(25));
        }
        1 => {
            // Gaming Dynamic: the complete hardware OPP table under the
            // load-based governor, with GED and zero-latency power enabled.
            let _ = service_control::write("/sys/module/ged/parameters/gpu_dvfs_enable", "1");
            let _ = gpu_write_file(
                "/sys/class/devfreq/13000000.mali/max_freq",
                "/sys/class/misc/mali0/device/devfreq/13000000.mali/max_freq",
                "1300000000",
            );
            let _ = gpu_write_file(
                "/sys/class/devfreq/13000000.mali/min_freq",
                "/sys/class/misc/mali0/device/devfreq/13000000.mali/min_freq",
                "260000000",
            );
            let _ = gpu_write_file(
                "/sys/class/devfreq/13000000.mali/governor",
                "/sys/class/misc/mali0/device/devfreq/13000000.mali/governor",
                "simple_ondemand",
            );
            let _ = service_control::write("/sys/kernel/ged/hal/custom_boost_gpu_freq", "40");
            let _ = service_control::write("/sys/kernel/ged/hal/custom_upbound_gpu_freq", "0");
            let _ = service_control::write("/sys/module/ged/parameters/gpu_bottom_freq", "260000");
            let _ =
                service_control::write("/sys/module/ged/parameters/gpu_cust_boost_freq", "260000");
            let _ = service_control::write(
                "/sys/module/ged/parameters/gpu_cust_upbound_freq",
                "1300000",
            );
            let _ =
                service_control::write("/sys/class/misc/mali0/device/power_policy", "always_on");
            let _ = service_control::write("/sys/kernel/ged/hal/gpu_boost_level", "1");
            let _ = service_control::write("/sys/module/ged/parameters/ged_boost_enable", "1");
            let _ = service_control::write("/sys/module/ged/parameters/boost_gpu_enable", "1");
            let _ = service_control::write("/sys/module/ged/parameters/ged_smart_boost", "1");
        }
        2 => {
            // Battery Saver: lowest governor with a 598 MHz hard ceiling.
            let _ = service_control::write("/sys/module/ged/parameters/gpu_dvfs_enable", "1");
            let _ = gpu_write_file(
                "/sys/class/devfreq/13000000.mali/min_freq",
                "/sys/class/misc/mali0/device/devfreq/13000000.mali/min_freq",
                "260000000",
            );
            let _ = gpu_write_file(
                "/sys/class/devfreq/13000000.mali/max_freq",
                "/sys/class/misc/mali0/device/devfreq/13000000.mali/max_freq",
                "598000000",
            );
            let _ = gpu_write_file(
                "/sys/class/devfreq/13000000.mali/governor",
                "/sys/class/misc/mali0/device/devfreq/13000000.mali/governor",
                "powersave",
            );
            let _ = service_control::write("/sys/kernel/ged/hal/custom_boost_gpu_freq", "40");
            let _ = service_control::write("/sys/kernel/ged/hal/custom_upbound_gpu_freq", "27");
            let _ = service_control::write("/sys/module/ged/parameters/gpu_bottom_freq", "260000");
            let _ =
                service_control::write("/sys/module/ged/parameters/gpu_cust_boost_freq", "260000");
            let _ = service_control::write(
                "/sys/module/ged/parameters/gpu_cust_upbound_freq",
                "598000",
            );
            let _ = service_control::write(
                "/sys/class/misc/mali0/device/power_policy",
                "coarse_demand",
            );
            let _ = service_control::write("/sys/kernel/ged/hal/gpu_boost_level", "0");
            let _ = service_control::write("/sys/module/ged/parameters/ged_boost_enable", "0");
            let _ = service_control::write("/sys/module/ged/parameters/boost_gpu_enable", "0");
            let _ = service_control::write("/sys/module/ged/parameters/ged_smart_boost", "0");
        }
        _ => {
            // Stock Balanced hands DVFS back to the MediaTek power HAL. Rodin's
            // stock governor is `dummy`; the vendor service then owns live caps.
            let _ = service_control::write("/sys/module/ged/parameters/gpu_dvfs_enable", "1");
            let _ = gpu_write_file(
                "/sys/class/devfreq/13000000.mali/max_freq",
                "/sys/class/misc/mali0/device/devfreq/13000000.mali/max_freq",
                "1300000000",
            );
            let _ = gpu_write_file(
                "/sys/class/devfreq/13000000.mali/min_freq",
                "/sys/class/misc/mali0/device/devfreq/13000000.mali/min_freq",
                "260000000",
            );
            let _ = gpu_write_file(
                "/sys/class/devfreq/13000000.mali/governor",
                "/sys/class/misc/mali0/device/devfreq/13000000.mali/governor",
                "dummy",
            );
            let _ = service_control::write("/sys/kernel/ged/hal/custom_boost_gpu_freq", "40");
            let _ = service_control::write("/sys/kernel/ged/hal/custom_upbound_gpu_freq", "0");
            let _ = service_control::write("/sys/module/ged/parameters/gpu_bottom_freq", "260000");
            let _ =
                service_control::write("/sys/module/ged/parameters/gpu_cust_boost_freq", "260000");
            let _ = service_control::write(
                "/sys/module/ged/parameters/gpu_cust_upbound_freq",
                "1300000",
            );
            let _ = service_control::write(
                "/sys/class/misc/mali0/device/power_policy",
                "coarse_demand",
            );
            let _ = service_control::write("/sys/kernel/ged/hal/gpu_boost_level", "0");
            let _ = service_control::write("/sys/module/ged/parameters/ged_boost_enable", "0");
            let _ = service_control::write("/sys/module/ged/parameters/boost_gpu_enable", "0");
            let _ = service_control::write("/sys/module/ged/parameters/ged_smart_boost", "0");
        }
    }

    gpu_profile_verified(profile)
}

pub fn apply_performance_profile(profile: i32) -> Result<(), String> {
    if !matches!(profile, 0..=3) {
        return Err("invalid performance profile".into());
    }

    apply_profile(profile, profile)
}

fn recovery_hardware_profile(saved: i32) -> i32 {
    // An unset selection still needs to release the temporary GPU controls.
    // Apply the existing OEM profile without saving an explicit selection.
    if saved == -1 { 0 } else { saved }
}

pub(super) fn restore_performance_profile(saved: i32) -> Result<(), String> {
    let profile = recovery_hardware_profile(saved);
    if !matches!(profile, 0..=3) {
        return Err("invalid performance profile".into());
    }
    apply_profile(profile, saved)
}

fn apply_profile(profile: i32, selection: i32) -> Result<(), String> {
    // A profile transition is one hardware transaction. Exclude the
    // maintenance and dynamic guards so the previous profile cannot win a
    // final write while the new Mali state is being established.
    let _profile_guard = gpu_profile_apply_lock()
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner());

    let mut verified = enforce_performance_profile(profile);

    PERFORMANCE_STATE.store(selection, Ordering::Release);

    let persistence = match profile {
        3 => mutate_persisted_state(|state| {
            state.perf = 3;
            state.gpu_uncap = 1;
            state.gpu_min_freq_mhz = 1300;
            state.gpu_max_freq_mhz = 1300;
            state.gpu_ged_boost = 1;
            state.gpu = "performance".to_string();
            state.gpu_governor = "performance".to_string();
            state.gpu_power_policy = "always_on".to_string();
            state.gpu_profile_cpu_isolated = 1;
        }),
        1 => mutate_persisted_state(|state| {
            state.perf = 1;
            state.gpu_uncap = 0;
            state.gpu_min_freq_mhz = 260;
            state.gpu_max_freq_mhz = 1300;
            state.gpu_ged_boost = 1;
            state.gpu = "simple_ondemand".to_string();
            state.gpu_governor = "simple_ondemand".to_string();
            state.gpu_power_policy = "always_on".to_string();
            state.gpu_profile_cpu_isolated = 1;
        }),
        2 => mutate_persisted_state(|state| {
            state.perf = 2;
            state.gpu_uncap = 0;
            state.gpu_min_freq_mhz = 260;
            state.gpu_max_freq_mhz = 598;
            state.gpu_ged_boost = 0;
            state.gpu = "powersave".to_string();
            state.gpu_governor = "powersave".to_string();
            state.gpu_power_policy = "coarse_demand".to_string();
            state.gpu_profile_cpu_isolated = 1;
        }),
        _ => mutate_persisted_state(|state| {
            state.perf = 0;
            state.gpu_uncap = 0;
            state.gpu_min_freq_mhz = 0;
            state.gpu_max_freq_mhz = 0;
            state.gpu_ged_boost = 0;
            state.gpu = "dummy".to_string();
            state.gpu_governor = "dummy".to_string();
            state.gpu_power_policy = "coarse_demand".to_string();
            state.gpu_profile_cpu_isolated = 1;
        }),
    };
    persistence?;

    // Some vendor GED workers can rewrite a flag while the profile transaction
    // is still settling. Reassert the profile-owned boost state after publishing
    // PERFORMANCE_STATE so callers receive the final verified result rather
    // than a transient false failure.
    for _ in 0..3 {
        if verified {
            break;
        }
        let _ = set_gpu_ged_boost(profile_uses_ged_boost(profile));
        std::thread::sleep(Duration::from_millis(20));
        verified = gpu_profile_verified(profile);
    }

    PERFORMANCE_PROFILE_SUPPORTED.store(1, Ordering::Release);
    PERFORMANCE_PROFILE_VERIFIED.store(1, Ordering::Release);
    PERFORMANCE_PROFILE_OK.store(if verified { 1 } else { 0 }, Ordering::Release);

    if verified || gpu_profile_configured(profile) {
        Ok(())
    } else {
        Err(format!(
            "GPU profile {profile} verify failed: min={} max={} governor={} GED={} policy={}",
            gpu_get_min_freq_mhz(),
            gpu_get_max_freq_mhz(),
            gpu_get_governor(),
            gpu_get_ged_boost(),
            gpu_get_power_policy(),
        ))
    }
}

pub(super) static PERFORMANCE_PROFILE_SUPPORTED: AtomicI32 = AtomicI32::new(-1);
pub(super) static PERFORMANCE_PROFILE_VERIFIED: AtomicI32 = AtomicI32::new(-1);
pub(super) static PERFORMANCE_PROFILE_OK: AtomicI32 = AtomicI32::new(-1);

#[cfg(test)]
mod tests {
    use super::*;
    use crate::persistence::PersistedState;

    #[test]
    fn unset_saved_selection_recovers_stock_hardware_profile() {
        let saved: PersistedState = serde_json::from_str(r#"{"perf":-1}"#).unwrap();
        assert_eq!(saved.perf, -1);
        assert_eq!(recovery_hardware_profile(saved.perf), 0);
        for explicit in 0..=3 {
            assert_eq!(recovery_hardware_profile(explicit), explicit);
        }
        assert_eq!(
            apply_performance_profile(saved.perf).unwrap_err(),
            "invalid performance profile"
        );
    }
}
