use crate::persistence::{mutate_persisted_state, persisted_state};
use crate::profile::{
    PERFORMANCE_STATE, clear_gpu_cooling_cap, profile_uses_ged_boost, settle_beast_gpu_lock,
};
use crate::service_control;
use crate::system_io::{read_trimmed, write_verified};
use std::fs;
use std::io::Read;
use std::path::Path;
use std::sync::atomic::Ordering;
use std::sync::{Mutex, OnceLock};
use std::time::Duration;

pub(super) fn gpu_governor() -> String {
    read_trimmed("/sys/class/devfreq/13000000.mali/governor").unwrap_or_else(|_| "unknown".into())
}

pub(super) fn set_gpu_governor(governor: &str) -> Result<(), String> {
    const SAFE: &[&str] = &[
        "dummy",
        "powersave",
        "performance",
        "simple_ondemand",
        "userspace",
    ];
    if !SAFE.contains(&governor) {
        return Err("invalid gpu governor request".into());
    }
    let path = Path::new("/sys/class/misc/mali0/device/devfreq/13000000.mali/governor");
    let actual = write_verified(path, governor)?;
    if actual == governor {
        mutate_persisted_state(|state| {
            state.gpu = governor.to_string();
            state.gpu_governor = governor.to_string();
        })?;
        Ok(())
    } else {
        Err(format!("gpu governor verify {actual}"))
    }
}

static GPU_PROFILE_APPLY_LOCK: OnceLock<Mutex<()>> = OnceLock::new();

pub(super) fn gpu_profile_apply_lock() -> &'static Mutex<()> {
    GPU_PROFILE_APPLY_LOCK.get_or_init(|| Mutex::new(()))
}

fn gpu_read_file(primary: &str, fallback: &str) -> Option<String> {
    fs::read_to_string(primary)
        .or_else(|_| fs::read_to_string(fallback))
        .ok()
}

pub(super) fn gpu_write_file(primary: &str, fallback: &str, value: &str) -> Result<(), String> {
    let mut wrote = false;
    let mut errors = Vec::new();

    for path in [primary, fallback] {
        if !Path::new(path).exists() {
            continue;
        }
        match service_control::write(path, value) {
            Ok(()) => wrote = true,
            Err(error) => errors.push(format!("{path}: {error}")),
        }
    }

    if wrote {
        Ok(())
    } else if errors.is_empty() {
        Err(format!("GPU control node missing: {primary} or {fallback}"))
    } else {
        Err(format!("GPU control write failed: {}", errors.join("; ")))
    }
}

fn gpu_read_raw(path: &str) -> Option<String> {
    let mut f = fs::File::open(path).ok()?;
    let mut buf = [0u8; 256];
    let n = f.read(&mut buf).ok()?;
    if n == 0 {
        return None;
    }
    String::from_utf8(buf[..n].to_vec()).ok()
}

pub(super) fn gpu_get_loading() -> i32 {
    if let Some(s) = gpu_read_raw("/sys/kernel/ged/hal/gpu_utilization")
        && let Some(first) = s.split_whitespace().next()
        && let Ok(val) = first.parse::<i32>()
    {
        return val.clamp(0, 100);
    }
    gpu_read_raw("/sys/module/ged/parameters/gpu_loading")
        .and_then(|s| s.trim().parse().ok())
        .unwrap_or(0)
}

pub(super) fn gpu_get_cur_opp_index() -> i32 {
    gpu_read_raw("/sys/kernel/ged/hal/current_freqency")
        .and_then(|value| {
            value
                .split_whitespace()
                .next()
                .and_then(|part| part.parse::<i32>().ok())
        })
        .unwrap_or(40)
}

pub(super) fn gpu_get_lowest_opp_index() -> i32 {
    gpu_read_raw("/sys/kernel/ged/hal/total_gpu_freq_level_count")
        .and_then(|value| {
            value
                .split_whitespace()
                .next()
                .and_then(|part| part.parse::<i32>().ok())
        })
        .map(|count| count.saturating_sub(1))
        .or_else(|| {
            gpu_read_raw("/sys/class/devfreq/13000000.mali/available_frequencies")
                .map(|value| value.split_whitespace().count().saturating_sub(1) as i32)
        })
        .unwrap_or(40)
        .clamp(0, 255)
}

pub(super) fn gaming_dynamic_target_opp(load: i32, current_opp: i32, lowest_opp: i32) -> i32 {
    let load = load.clamp(0, 100);
    let current_opp = current_opp.clamp(0, lowest_opp);

    if load >= 85 {
        0
    } else if load >= 70 {
        current_opp.saturating_sub(8)
    } else if load >= 55 {
        current_opp.saturating_sub(4)
    } else if load >= 40 {
        current_opp.saturating_sub(2)
    } else if load <= 10 {
        lowest_opp
    } else if load <= 20 {
        (current_opp + 8).min(lowest_opp)
    } else if load <= 30 {
        (current_opp + 4).min(lowest_opp)
    } else {
        current_opp
    }
}

pub(super) fn parse_ged_current_frequency_mhz(raw: &str) -> Option<i32> {
    let value = raw
        .split_whitespace()
        .filter_map(|part| part.parse::<i64>().ok())
        .next_back()?;

    if value <= 0 {
        None
    } else if value > 10_000_000 {
        Some((value / 1_000_000) as i32)
    } else if value > 1_300 {
        Some((value / 1_000) as i32)
    } else {
        Some(value as i32)
    }
}

pub(super) fn gpu_get_cur_freq_mhz() -> i32 {
    // MediaTek GED reports the active OPP (for example `40 260000`). The
    // generic devfreq node can expose a 26 MHz deep-idle clock instead, which
    // is useful for power debugging but not the live OPP selected by GED.
    if let Some(mhz) = gpu_read_raw("/sys/kernel/ged/hal/current_freqency")
        .as_deref()
        .and_then(parse_ged_current_frequency_mhz)
    {
        return mhz;
    }

    gpu_read_raw("/sys/class/devfreq/13000000.mali/cur_freq")
        .or_else(|| gpu_read_raw("/sys/class/misc/mali0/device/devfreq/13000000.mali/cur_freq"))
        .and_then(|s| s.trim().parse::<i64>().ok())
        .filter(|hz| *hz > 0)
        .map(|hz| (hz / 1_000_000) as i32)
        .unwrap_or(0)
}

pub(super) fn gpu_get_min_freq_mhz() -> i32 {
    gpu_read_file(
        "/sys/class/devfreq/13000000.mali/min_freq",
        "/sys/class/misc/mali0/device/devfreq/13000000.mali/min_freq",
    )
    .and_then(|s| s.trim().parse::<i64>().ok())
    .map(|hz| (hz / 1_000_000) as i32)
    .unwrap_or(260)
}

pub(super) fn gpu_get_max_freq_mhz() -> i32 {
    gpu_read_file(
        "/sys/class/devfreq/13000000.mali/max_freq",
        "/sys/class/misc/mali0/device/devfreq/13000000.mali/max_freq",
    )
    .and_then(|s| s.trim().parse::<i64>().ok())
    .map(|hz| (hz / 1_000_000) as i32)
    .unwrap_or(650)
}

pub(super) fn gpu_get_governor() -> String {
    gpu_read_file(
        "/sys/class/devfreq/13000000.mali/governor",
        "/sys/class/misc/mali0/device/devfreq/13000000.mali/governor",
    )
    .map(|s| s.trim().to_string())
    .unwrap_or_else(|| "simple_ondemand".to_string())
}

fn gpu_get_ged_master_flag() -> i32 {
    fs::read_to_string("/sys/module/ged/parameters/ged_boost_enable")
        .ok()
        .and_then(|s| s.trim().parse().ok())
        .unwrap_or(0)
}

fn gpu_flag(path: &str) -> i32 {
    fs::read_to_string(path)
        .ok()
        .and_then(|s| s.trim().parse().ok())
        .unwrap_or(-1)
}

pub(super) fn gpu_get_ged_boost() -> i32 {
    if gpu_get_ged_master_flag() == 1
        && gpu_flag("/sys/module/ged/parameters/boost_gpu_enable") == 1
        && gpu_flag("/sys/module/ged/parameters/ged_smart_boost") == 1
    {
        1
    } else {
        0
    }
}

pub(super) fn gpu_boost_pipeline_matches(enabled: bool) -> bool {
    let expected = if enabled { 1 } else { 0 };
    gpu_get_ged_master_flag() == expected
        && gpu_flag("/sys/module/ged/parameters/boost_gpu_enable") == expected
        && gpu_flag("/sys/module/ged/parameters/ged_smart_boost") == expected
}

pub(super) fn gpu_get_thermal_state() -> i32 {
    fs::read_to_string("/sys/class/thermal/cooling_device3/cur_state")
        .ok()
        .and_then(|s| s.trim().parse().ok())
        .unwrap_or(-1)
}

pub(super) fn gpu_get_dvfs_enabled() -> i32 {
    fs::read_to_string("/sys/module/ged/parameters/gpu_dvfs_enable")
        .ok()
        .and_then(|s| s.trim().parse().ok())
        .unwrap_or(-1)
}

pub(super) fn gpu_get_uncap_active() -> i32 {
    if gpu_get_min_freq_mhz() == 1300
        && gpu_get_max_freq_mhz() == 1300
        && gpu_get_cur_freq_mhz() == 1300
        && gpu_get_governor() == "performance"
        && gpu_get_dvfs_enabled() == 0
        && gpu_get_power_policy() == "always_on"
    {
        1
    } else {
        0
    }
}

pub(super) fn gpu_profile_verified(profile: i32) -> bool {
    let min = gpu_get_min_freq_mhz();
    let max = gpu_get_max_freq_mhz();
    let governor = gpu_get_governor();
    let dvfs = gpu_get_dvfs_enabled();
    let power_policy = gpu_get_power_policy();

    match profile {
        3 => {
            min == 1300
                && max == 1300
                && gpu_get_cur_freq_mhz() == 1300
                && governor == "performance"
                && gpu_boost_pipeline_matches(true)
                && dvfs == 0
                && power_policy == "always_on"
        }
        1 => {
            min == 260
                && max == 1300
                && governor == "simple_ondemand"
                && gpu_boost_pipeline_matches(true)
                && dvfs == 1
                && power_policy == "always_on"
        }
        2 => {
            min == 260
                && max == 598
                && governor == "powersave"
                && gpu_boost_pipeline_matches(false)
                && dvfs == 1
                && power_policy == "coarse_demand"
        }
        _ => {
            governor == "dummy"
                && gpu_boost_pipeline_matches(false)
                && dvfs == 1
                && power_policy == "coarse_demand"
        }
    }
}

pub(super) fn gpu_profile_configured(profile: i32) -> bool {
    let min = gpu_get_min_freq_mhz();
    let max = gpu_get_max_freq_mhz();
    let governor = gpu_get_governor();
    let dvfs = gpu_get_dvfs_enabled();
    let power_policy = gpu_get_power_policy();
    let thermal_limited = gpu_get_thermal_state() > 0;

    match profile {
        3 => {
            min == 1300
                && max == 1300
                && gpu_get_cur_freq_mhz() == 1300
                && governor == "performance"
                && gpu_boost_pipeline_matches(true)
                && dvfs == 0
                && power_policy == "always_on"
        }
        1 => {
            min == 260
                && (max == 1300 || (thermal_limited && (260..1300).contains(&max)))
                && governor == "simple_ondemand"
                && gpu_boost_pipeline_matches(true)
                && dvfs == 1
                && power_policy == "always_on"
        }
        2 => {
            min == 260
                && (max == 598 || (thermal_limited && max < 598))
                && governor == "powersave"
                && gpu_boost_pipeline_matches(false)
                && dvfs == 1
                && power_policy == "coarse_demand"
        }
        _ => {
            governor == "dummy"
                && gpu_boost_pipeline_matches(false)
                && dvfs == 1
                && power_policy == "coarse_demand"
        }
    }
}

pub(super) fn set_gpu_min_freq(mhz: i32) -> Result<(), String> {
    if !(260..=1300).contains(&mhz) {
        return Err("GPU minimum frequency must be 260-1300 MHz".into());
    }
    let hz = (mhz as u64) * 1_000_000;
    let khz = (mhz as u64) * 1_000;
    let opp_boost = ((1300 - mhz) / 26).clamp(0, 40);
    let _ = service_control::write(
        "/sys/kernel/ged/hal/custom_boost_gpu_freq",
        opp_boost.to_string(),
    );
    gpu_write_file(
        "/sys/class/devfreq/13000000.mali/min_freq",
        "/sys/class/misc/mali0/device/devfreq/13000000.mali/min_freq",
        &hz.to_string(),
    )?;
    let _ = service_control::write(
        "/sys/module/ged/parameters/gpu_bottom_freq",
        khz.to_string(),
    );
    let _ = service_control::write(
        "/sys/module/ged/parameters/gpu_cust_boost_freq",
        khz.to_string(),
    );
    if gpu_get_min_freq_mhz() != mhz {
        return Err(format!(
            "GPU minimum frequency verify failed: requested {mhz} MHz, live {} MHz",
            gpu_get_min_freq_mhz()
        ));
    }
    mutate_persisted_state(|state| {
        state.gpu_min_freq_mhz = mhz;
        if mhz < 1300 {
            state.gpu_uncap = 0;
        }
    })?;
    Ok(())
}

pub(super) fn set_gpu_max_freq(mhz: i32) -> Result<(), String> {
    if !(260..=1300).contains(&mhz) {
        return Err("GPU maximum frequency must be 260-1300 MHz".into());
    }
    let hz = (mhz as u64) * 1_000_000;
    let khz = (mhz as u64) * 1_000;
    let opp_upbound = ((1300 - mhz) / 26).clamp(0, 40);
    let _ = service_control::write(
        "/sys/kernel/ged/hal/custom_upbound_gpu_freq",
        opp_upbound.to_string(),
    );
    gpu_write_file(
        "/sys/class/devfreq/13000000.mali/max_freq",
        "/sys/class/misc/mali0/device/devfreq/13000000.mali/max_freq",
        &hz.to_string(),
    )?;
    let _ = service_control::write(
        "/sys/module/ged/parameters/gpu_cust_upbound_freq",
        khz.to_string(),
    );
    if gpu_get_max_freq_mhz() != mhz {
        return Err(format!(
            "GPU maximum frequency verify failed: requested {mhz} MHz, live {} MHz",
            gpu_get_max_freq_mhz()
        ));
    }
    mutate_persisted_state(|state| {
        state.gpu_max_freq_mhz = mhz;
        if mhz < 1300 {
            state.gpu_uncap = 0;
        }
    })?;
    Ok(())
}

pub(super) fn set_gpu_ged_boost(enable: bool) -> Result<(), String> {
    let active_profile = PERFORMANCE_STATE.load(Ordering::Acquire);
    let required = profile_uses_ged_boost(active_profile);
    if enable != required {
        return Err(format!(
            "GED boost is controlled by GPU profile {active_profile}: expected {}",
            if required { "on" } else { "off" }
        ));
    }

    let val = if enable { "1" } else { "0" };
    for path in [
        "/sys/module/ged/parameters/ged_boost_enable",
        "/sys/module/ged/parameters/boost_gpu_enable",
        "/sys/module/ged/parameters/ged_smart_boost",
    ] {
        let actual = write_verified(Path::new(path), val)?;
        if actual != val {
            return Err(format!(
                "GED boost verify {path}: expected {val}, live {actual}"
            ));
        }
    }
    if !gpu_boost_pipeline_matches(enable) {
        return Err("GED boost pipeline did not retain the requested state".into());
    }
    mutate_persisted_state(|state| {
        state.gpu_ged_boost = if enable { 1 } else { 0 };
    })?;
    Ok(())
}

pub(super) fn set_gpu_uncap(enable: bool) -> Result<(), String> {
    let mut beast_locked = true;

    if enable {
        clear_gpu_cooling_cap();
        beast_locked = settle_beast_gpu_lock(60, Duration::from_millis(25));
    } else {
        service_control::write("/sys/class/misc/mali0/device/power_policy", "coarse_demand")
            .map_err(|error| format!("GPU power policy write failed: {error}"))?;
        let _ = service_control::write("/sys/kernel/ged/hal/custom_boost_gpu_freq", "40");
        let _ = service_control::write("/sys/kernel/ged/hal/custom_upbound_gpu_freq", "0");
        let _ = service_control::write("/sys/kernel/ged/hal/gpu_boost_level", "0");
        gpu_write_file(
            "/sys/class/devfreq/13000000.mali/min_freq",
            "/sys/class/misc/mali0/device/devfreq/13000000.mali/min_freq",
            "260000000",
        )?;
        gpu_write_file(
            "/sys/class/devfreq/13000000.mali/max_freq",
            "/sys/class/misc/mali0/device/devfreq/13000000.mali/max_freq",
            "1300000000",
        )?;
        let _ = service_control::write("/sys/module/ged/parameters/gpu_bottom_freq", "260000");
        let _ = service_control::write("/sys/module/ged/parameters/gpu_cust_boost_freq", "260000");
        let _ = service_control::write(
            "/sys/module/ged/parameters/gpu_cust_upbound_freq",
            "1300000",
        );
        let _ = service_control::write("/sys/module/ged/parameters/gpu_dvfs_enable", "1");
        let _ = service_control::write("/sys/module/ged/parameters/ged_boost_enable", "0");
        let _ = service_control::write("/sys/module/ged/parameters/boost_gpu_enable", "0");
        let _ = service_control::write("/sys/module/ged/parameters/ged_smart_boost", "0");
        gpu_write_file(
            "/sys/class/devfreq/13000000.mali/governor",
            "/sys/class/misc/mali0/device/devfreq/13000000.mali/governor",
            "simple_ondemand",
        )?;
        if gpu_get_min_freq_mhz() != 260
            || gpu_get_max_freq_mhz() != 1300
            || gpu_get_governor() != "simple_ondemand"
            || gpu_get_power_policy() != "coarse_demand"
            || gpu_get_dvfs_enabled() != 1
            || !gpu_boost_pipeline_matches(false)
        {
            return Err("GPU dynamic-state reset did not verify".into());
        }
    }
    mutate_persisted_state(|state| {
        state.gpu_uncap = if enable { 1 } else { 0 };
        if enable {
            state.gpu_min_freq_mhz = 1300;
            state.gpu_max_freq_mhz = 1300;
            state.gpu_ged_boost = 1;
            state.gpu_power_policy = "always_on".to_string();
            state.gpu = "performance".to_string();
            state.gpu_governor = "performance".to_string();
        } else {
            state.gpu_min_freq_mhz = 260;
            state.gpu_max_freq_mhz = 1300;
            state.gpu_ged_boost = 0;
            state.gpu_power_policy = "coarse_demand".to_string();
            state.gpu = "simple_ondemand".to_string();
            state.gpu_governor = "simple_ondemand".to_string();
        }
    })?;

    if enable && !beast_locked {
        Err("Beast OPP 0 is armed and will lock when the GPU becomes active".into())
    } else {
        Ok(())
    }
}

pub(super) fn gpu_get_power_policy() -> String {
    fs::read_to_string("/sys/class/misc/mali0/device/power_policy")
        .ok()
        .map(|s| {
            if s.contains("[always_on]") {
                "always_on".to_string()
            } else if s.contains("[coarse_demand]") {
                "coarse_demand".to_string()
            } else {
                s.trim().to_string()
            }
        })
        .unwrap_or_else(|| {
            persisted_state()
                .lock()
                .ok()
                .map(|s| s.gpu_power_policy.clone())
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| "coarse_demand".to_string())
        })
}

pub(super) fn set_gpu_power_policy(policy: &str) -> Result<(), String> {
    let valid = match policy.trim() {
        "always_on" | "1" => "always_on",
        _ => "coarse_demand",
    };
    service_control::write("/sys/class/misc/mali0/device/power_policy", valid)
        .map_err(|error| format!("GPU power policy write failed: {error}"))?;
    if gpu_get_power_policy() != valid {
        return Err(format!(
            "GPU power policy verify failed: requested {valid}, live {}",
            gpu_get_power_policy()
        ));
    }
    mutate_persisted_state(|state| {
        state.gpu_power_policy = valid.to_string();
    })?;
    Ok(())
}
