use crate::persistence::{PersistedState, mutate_persisted_state, persisted_state};
use crate::service_control;
use crate::system_io::{list_contains, read_trimmed, valid_sysfs_option, write_verified};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicI32, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::Duration;

pub(super) fn read_cpu_online_mask_string() -> String {
    read_trimmed("/sys/devices/system/cpu/online").unwrap_or_else(|_| "NA".into())
}

pub(super) fn live_cpu_mask() -> i32 {
    let mut mask = 0x01;

    for cpu in 1..=7 {
        let path = format!("/sys/devices/system/cpu/cpu{cpu}/online");

        if read_trimmed(&path)
            .map(|value| value == "1")
            .unwrap_or(false)
        {
            mask |= 1 << cpu;
        }
    }

    mask
}

fn core_ctl_paths() -> Vec<PathBuf> {
    let mut paths = Vec::<PathBuf>::new();

    for cpu in 0..=7 {
        let path = PathBuf::from(format!("/sys/devices/system/cpu/cpu{cpu}/core_ctl/enable"));

        if path.exists() && !paths.contains(&path) {
            paths.push(path);
        }
    }

    for policy in [0, 4, 7] {
        let path = PathBuf::from(format!(
            "/sys/devices/system/cpu/cpufreq/policy{policy}/core_ctl/enable"
        ));

        if path.exists() && !paths.contains(&path) {
            paths.push(path);
        }
    }

    let global = PathBuf::from("/sys/devices/system/cpu/core_ctl/enable");

    if global.exists() && !paths.contains(&global) {
        paths.push(global);
    }

    paths
}

pub(super) fn set_core_ctl_enabled(enabled: bool) -> Result<usize, String> {
    let paths = core_ctl_paths();

    CORE_CTL_NODE_COUNT.store(paths.len() as i32, Ordering::Release);

    let desired = if enabled { "1" } else { "0" };

    for path in &paths {
        let actual = write_verified(path, desired)?;

        if actual != desired {
            return Err(format!("core_ctl verify {}={actual}", path.display()));
        }
    }

    Ok(paths.len())
}

fn write_cpu_online(cpu: usize, online: bool) -> Result<(), String> {
    if !(1..=7).contains(&cpu) {
        return Err("CPU0 is pinned online; valid manual cores are CPU1-CPU7".into());
    }

    let path = PathBuf::from(format!("/sys/devices/system/cpu/cpu{cpu}/online"));

    if !path.exists() {
        return Err(format!("CPU{cpu} online node missing"));
    }

    let desired = if online { "1" } else { "0" };
    // Avoid redundant hotplug transitions. Vendor CPU teardown can briefly
    // return EBUSY while migrating work; retry only that transient, finitely.
    if read_trimmed(&path)? == desired {
        return Ok(());
    }
    for attempt in 0..3 {
        match service_control::write(&path, format!("{desired}\n")) {
            Ok(()) => break,
            Err(error) if error.raw_os_error() == Some(16) && attempt < 2 => {
                std::thread::sleep(Duration::from_millis(20 * (attempt + 1)));
            }
            Err(error) => return Err(format!("write {}: {error}", path.display())),
        }
    }
    let actual = read_trimmed(&path)?;

    if actual != desired {
        return Err(format!(
            "CPU{cpu} online verify expected={desired} actual={actual}"
        ));
    }

    Ok(())
}

pub(super) fn apply_saved_cpu_mask(mask: i32) -> Result<(), String> {
    let mask = (mask | 0x01) & 0xFF;

    for cpu in 1..=7 {
        if (mask & (1 << cpu)) != 0 {
            write_cpu_online(cpu, true)?;
        }
    }

    for cpu in 1..=7 {
        if (mask & (1 << cpu)) == 0 {
            write_cpu_online(cpu, false)?;
        }
    }

    let actual = live_cpu_mask();

    if actual != mask {
        return Err(format!(
            "CPU online mask verify expected=0x{mask:02x} actual=0x{actual:02x}"
        ));
    }

    Ok(())
}

pub(super) fn set_cpu_manual(enabled: bool) -> Result<(), String> {
    CPU_WRITE_ACK.store(-1, Ordering::Release);

    let result = (|| -> Result<(), String> {
        if enabled {
            let _ = set_core_ctl_enabled(false)?;
            let current = live_cpu_mask();

            mutate_persisted_state(|state| {
                state.cpu_manual = 1;
                state.cpu_online_mask = current | 0x01;
            })?;
        } else {
            apply_saved_cpu_mask(0xFF)?;
            let _ = set_core_ctl_enabled(true)?;

            mutate_persisted_state(|state| {
                state.cpu_manual = 0;
                state.cpu_online_mask = 0xFF;
            })?;
        }

        Ok(())
    })();

    CPU_WRITE_ACK.store(if result.is_ok() { 1 } else { 0 }, Ordering::Release);

    result
}

pub(super) fn set_cpu_core(cpu: usize, online: bool) -> Result<(), String> {
    let manual = persisted_state()
        .lock()
        .ok()
        .map(|state| state.cpu_manual == 1)
        .unwrap_or(false);

    if !manual {
        CPU_WRITE_ACK.store(0, Ordering::Release);
        return Err("manual CPU core control is disabled".into());
    }

    CPU_WRITE_ACK.store(-1, Ordering::Release);

    match write_cpu_online(cpu, online) {
        Ok(()) => {
            let mask = live_cpu_mask();

            let persisted = mutate_persisted_state(|state| {
                state.cpu_online_mask = mask | 0x01;
            });
            CPU_WRITE_ACK.store(if persisted.is_ok() { 1 } else { 0 }, Ordering::Release);
            persisted
        }
        Err(error) => {
            CPU_WRITE_ACK.store(0, Ordering::Release);
            Err(error)
        }
    }
}

pub(super) fn restore_cpu_state() {
    let state = persisted_state()
        .lock()
        .ok()
        .map(|state| state.clone())
        .unwrap_or_default();

    if state.cpu_manual == 1 {
        let result =
            set_core_ctl_enabled(false).and_then(|_| apply_saved_cpu_mask(state.cpu_online_mask));

        CPU_WRITE_ACK.store(if result.is_ok() { 1 } else { 0 }, Ordering::Release);
    } else if state.cpu_manual == 0 {
        let result = apply_saved_cpu_mask(0xFF).and_then(|_| set_core_ctl_enabled(true));

        CPU_WRITE_ACK.store(if result.is_ok() { 1 } else { 0 }, Ordering::Release);

        if result.is_ok() {
            let _ = mutate_persisted_state(|state| {
                state.cpu_manual = 0;
                state.cpu_online_mask = 0xFF;
            });
        }
    }
}

pub(super) fn cpu_freq(cpu: usize) -> String {
    let candidates = [
        format!("/sys/devices/system/cpu/cpu{cpu}/cpufreq/scaling_cur_freq"),
        format!("/sys/devices/system/cpu/cpu{cpu}/cpufreq/cpuinfo_cur_freq"),
    ];
    for p in candidates {
        if let Ok(v) = read_trimmed(&p) {
            return v;
        }
    }
    "NA".into()
}

pub(super) fn policy_governor(policy: i32) -> String {
    read_trimmed(format!(
        "/sys/devices/system/cpu/cpufreq/policy{policy}/scaling_governor"
    ))
    .unwrap_or_else(|_| "unknown".into())
}

pub(super) fn set_cpu_governor(policy: i32, governor: &str) -> Result<(), String> {
    if !matches!(policy, 0 | 4 | 7) || !valid_sysfs_option(governor) {
        return Err("invalid cpu governor request".into());
    }
    let base = format!("/sys/devices/system/cpu/cpufreq/policy{policy}");
    let available = format!("{base}/scaling_available_governors");
    if !list_contains(&available, governor) {
        return Err(format!(
            "governor {governor} not available for policy{policy}"
        ));
    }
    let path = PathBuf::from(format!("{base}/scaling_governor"));
    let actual = write_verified(&path, governor)?;
    if actual == governor {
        Ok(())
    } else {
        Err(format!("cpu governor verify {actual}"))
    }
}

fn cpu_policy_default_range(policy: i32) -> Option<(i32, i32)> {
    match policy {
        0 => Some((300, 2100)),
        4 => Some((400, 3000)),
        7 => Some((1000, 3250)),
        _ => None,
    }
}

pub(super) fn parse_cpu_frequency_table(raw: &str) -> Vec<i32> {
    let mut frequencies = raw
        .split_whitespace()
        .filter_map(|value| value.parse::<i64>().ok())
        .filter(|khz| *khz > 0 && *khz % 1_000 == 0)
        .map(|khz| (khz / 1_000) as i32)
        .collect::<Vec<_>>();
    frequencies.sort_unstable();
    frequencies.dedup();
    frequencies
}

pub(super) fn parse_cpu_time_in_state(raw: &str) -> Vec<i32> {
    let mut frequencies = raw
        .lines()
        .filter_map(|line| line.split_whitespace().next())
        .filter_map(|value| value.parse::<i64>().ok())
        .filter(|khz| *khz > 0 && *khz % 1_000 == 0)
        .map(|khz| (khz / 1_000) as i32)
        .collect::<Vec<_>>();
    frequencies.sort_unstable();
    frequencies.dedup();
    frequencies
}

pub(super) fn cpu_available_frequencies(policy: i32) -> Vec<i32> {
    if !matches!(policy, 0 | 4 | 7) {
        return Vec::new();
    }

    let available = read_trimmed(format!(
        "/sys/devices/system/cpu/cpufreq/policy{policy}/scaling_available_frequencies"
    ))
    .map(|raw| parse_cpu_frequency_table(&raw))
    .unwrap_or_default();
    if !available.is_empty() {
        return available;
    }

    read_trimmed(format!(
        "/sys/devices/system/cpu/cpufreq/policy{policy}/stats/time_in_state"
    ))
    .map(|raw| parse_cpu_time_in_state(&raw))
    .unwrap_or_default()
}

pub(super) fn cpu_frequency_table_csv(policy: i32) -> String {
    cpu_available_frequencies(policy)
        .iter()
        .map(i32::to_string)
        .collect::<Vec<_>>()
        .join(",")
}

pub(super) fn read_cpu_cluster_limit(policy: i32, node: &str) -> Result<i32, String> {
    read_trimmed(format!(
        "/sys/devices/system/cpu/cpufreq/policy{policy}/{node}"
    ))
    .map_err(|error| format!("policy{policy} {node} read: {error}"))?
    .parse::<i64>()
    .map_err(|error| format!("policy{policy} {node} parse: {error}"))
    .and_then(|khz| {
        let mhz = (khz / 1_000) as i32;
        if mhz > 0 {
            Ok(mhz)
        } else {
            Err(format!("policy{policy} {node} reported {khz} kHz"))
        }
    })
}

fn get_cpu_cluster_live_limit(policy: i32, node: &str, fallback: i32) -> i32 {
    read_cpu_cluster_limit(policy, node).unwrap_or(fallback)
}

pub(super) fn get_cpu_cluster_live_min_freq(policy: i32) -> i32 {
    let fallback = cpu_policy_default_range(policy)
        .map(|range| range.0)
        .unwrap_or(0);
    get_cpu_cluster_live_limit(policy, "scaling_min_freq", fallback)
}

pub(super) fn get_cpu_cluster_live_max_freq(policy: i32) -> i32 {
    let fallback = cpu_policy_default_range(policy)
        .map(|range| range.1)
        .unwrap_or(0);
    get_cpu_cluster_live_limit(policy, "scaling_max_freq", fallback)
}

pub(super) fn persisted_cpu_range(state: &PersistedState, policy: i32) -> Option<(i32, i32)> {
    let range = match policy {
        0 => (state.cpu_min_freq0, state.cpu_max_freq0),
        4 => (state.cpu_min_freq4, state.cpu_max_freq4),
        7 => (state.cpu_min_freq7, state.cpu_max_freq7),
        _ => return None,
    };

    (range.0 > 0 && range.1 > 0).then_some(range)
}

fn effective_cpu_target_range(state: &PersistedState, policy: i32) -> (i32, i32) {
    persisted_cpu_range(state, policy).unwrap_or_else(|| {
        let defaults = cpu_policy_default_range(policy).unwrap_or((0, 0));
        (
            get_cpu_cluster_live_limit(policy, "scaling_min_freq", defaults.0),
            get_cpu_cluster_live_limit(policy, "scaling_max_freq", defaults.1),
        )
    })
}

pub(super) fn validate_cpu_frequency_range_against(
    policy: i32,
    min_mhz: i32,
    max_mhz: i32,
    available: &[i32],
) -> Result<(), String> {
    if !matches!(policy, 0 | 4 | 7) || min_mhz <= 0 || max_mhz <= 0 {
        return Err("invalid cpu frequency range".into());
    }
    if min_mhz > max_mhz {
        return Err("cpu minimum frequency exceeds maximum".into());
    }

    if available.is_empty() {
        return Err(format!("policy{policy} frequency table unavailable"));
    }
    if !available.contains(&min_mhz) {
        return Err(format!(
            "{min_mhz} MHz is not a supported policy{policy} frequency"
        ));
    }
    if !available.contains(&max_mhz) {
        return Err(format!(
            "{max_mhz} MHz is not a supported policy{policy} frequency"
        ));
    }

    Ok(())
}

fn validate_cpu_frequency_range(policy: i32, min_mhz: i32, max_mhz: i32) -> Result<(), String> {
    let available = cpu_available_frequencies(policy);
    validate_cpu_frequency_range_against(policy, min_mhz, max_mhz, &available)
}

pub(super) const MI_THERMAL_CPU_LIMITS: &str =
    "/sys/devices/virtual/thermal/thermal_message/cpu_limits";
const MI_THERMAL_SCONFIG: &str = "/sys/devices/virtual/thermal/thermal_message/sconfig";
pub(super) const MI_THERMAL_NO_LIMITS_MODE: i32 = 6;
pub(super) const MTK_POWERHAL_CPU_FREQ: &str = "/proc/powerhal_cpu_ctrl/perfserv_freq";

static CPU_FREQ_APPLY_LOCK: OnceLock<Mutex<()>> = OnceLock::new();

pub(super) fn cpu_freq_apply_lock() -> &'static Mutex<()> {
    CPU_FREQ_APPLY_LOCK.get_or_init(|| Mutex::new(()))
}

pub(super) fn mi_thermal_cpu_limit_request(policy: i32, max_mhz: i32) -> String {
    format!("cpu{policy} {}", max_mhz as i64 * 1_000)
}

pub(super) fn mtk_powerhal_cpu_range_request(policy: i32, min_mhz: i32, max_mhz: i32) -> String {
    format!(
        "{policy} {} {}",
        min_mhz as i64 * 1_000,
        max_mhz as i64 * 1_000
    )
}

pub(super) fn persisted_cpu_ranges_active(state: &PersistedState) -> bool {
    [
        (state.cpu_min_freq0, state.cpu_max_freq0),
        (state.cpu_min_freq4, state.cpu_max_freq4),
        (state.cpu_min_freq7, state.cpu_max_freq7),
    ]
    .into_iter()
    .any(|(min_mhz, max_mhz)| min_mhz > 0 && max_mhz > 0)
}

pub(super) fn valid_mi_thermal_config_mode(mode: i32) -> bool {
    (0..=0x800).contains(&mode)
}

pub(super) fn normalize_mi_thermal_config_mode(mode: i32) -> Result<i32, String> {
    // The kernel interface reports -1 until Xiaomi userspace publishes its
    // first explicit selection. mi_thermald is already running the normal
    // configuration at that point, so preserve it as mode 0 when taking
    // temporary ownership for a custom CPU range.
    if mode == -1 {
        Ok(0)
    } else if valid_mi_thermal_config_mode(mode) {
        Ok(mode)
    } else {
        Err(format!("MI thermal config reported invalid mode {mode}"))
    }
}

pub(super) fn read_mi_thermal_config_mode() -> Result<i32, String> {
    read_trimmed(MI_THERMAL_SCONFIG)
        .map_err(|error| format!("MI thermal config read: {error}"))?
        .parse::<i32>()
        .map_err(|error| format!("MI thermal config parse: {error}"))
        .and_then(normalize_mi_thermal_config_mode)
}

fn write_mi_thermal_config_mode(mode: i32) -> Result<(), String> {
    if !valid_mi_thermal_config_mode(mode) {
        return Err(format!("invalid MI thermal config mode {mode}"));
    }

    service_control::write(MI_THERMAL_SCONFIG, mode.to_string())
        .map_err(|error| format!("MI thermal config write: {error}"))?;
    let actual = read_mi_thermal_config_mode()?;
    if actual != mode {
        return Err(format!(
            "MI thermal config verify requested {mode}, live {actual}"
        ));
    }

    Ok(())
}

pub(super) fn ensure_cpu_unrestricted_mode_unlocked() -> Result<(), String> {
    CPU_THERMAL_MODE_ACK.store(-1, Ordering::Release);
    let result = (|| {
        let state = persisted_state()
            .lock()
            .ok()
            .map(|state| state.clone())
            .unwrap_or_default();
        let current = read_mi_thermal_config_mode()?;

        if state.cpu_thermal_mode_prev < 0 {
            mutate_persisted_state(|state| state.cpu_thermal_mode_prev = current)?;
        }

        if current != MI_THERMAL_NO_LIMITS_MODE {
            write_mi_thermal_config_mode(MI_THERMAL_NO_LIMITS_MODE)?;
            // mi_thermald reloads the selected encrypted policy asynchronously.
            // Let it remove the stock CPU algorithms before publishing cpufreq.
            std::thread::sleep(Duration::from_millis(300));
        }

        Ok(())
    })();
    CPU_THERMAL_MODE_ACK.store(if result.is_ok() { 1 } else { 0 }, Ordering::Release);
    result
}

pub(super) fn ensure_cpu_unrestricted_mode() -> Result<(), String> {
    let _guard = cpu_freq_apply_lock()
        .lock()
        .map_err(|_| "CPU frequency apply lock poisoned".to_string())?;
    ensure_cpu_unrestricted_mode_unlocked()
}

pub(super) fn restore_cpu_thermal_mode_unlocked() -> Result<(), String> {
    CPU_THERMAL_MODE_ACK.store(-1, Ordering::Release);
    let previous = persisted_state()
        .lock()
        .ok()
        .map(|state| state.cpu_thermal_mode_prev)
        .unwrap_or(-1);
    if previous < 0 {
        return Ok(());
    }

    let result = (|| {
        if read_mi_thermal_config_mode()? != previous {
            write_mi_thermal_config_mode(previous)?;
            std::thread::sleep(Duration::from_millis(300));
        }

        mutate_persisted_state(|state| state.cpu_thermal_mode_prev = -1)?;
        Ok(())
    })();
    CPU_THERMAL_MODE_ACK.store(if result.is_ok() { 1 } else { 0 }, Ordering::Release);
    result
}

pub(super) fn restore_cpu_thermal_mode() -> Result<(), String> {
    let _guard = cpu_freq_apply_lock()
        .lock()
        .map_err(|_| "CPU frequency apply lock poisoned".to_string())?;
    restore_cpu_thermal_mode_unlocked()
}

pub(super) fn write_optional_cpu_control(
    path: &str,
    value: &str,
    label: &str,
) -> Result<(), String> {
    if !Path::new(path).exists() {
        return Ok(());
    }

    service_control::write(path, value).map_err(|error| format!("{label} write: {error}"))
}

pub(super) fn apply_cluster_freq_controls_unlocked(
    policy: i32,
    min_mhz: i32,
    max_mhz: i32,
) -> Result<(), String> {
    validate_cpu_frequency_range(policy, min_mhz, max_mhz)?;

    let min_khz = min_mhz as i64 * 1_000;
    let max_khz = max_mhz as i64 * 1_000;
    let path_min = format!("/sys/devices/system/cpu/cpufreq/policy{policy}/scaling_min_freq");
    let path_max = format!("/sys/devices/system/cpu/cpufreq/policy{policy}/scaling_max_freq");

    let write_min = || {
        service_control::write(&path_min, format!("{min_khz}\n"))
            .map_err(|error| format!("policy{policy} minimum write: {error}"))
    };
    let write_max = || {
        service_control::write(&path_max, format!("{max_khz}\n"))
            .map_err(|error| format!("policy{policy} maximum write: {error}"))
    };

    let write_vendor_constraints = || {
        // Xiaomi's live Rodin thermal daemon writes this request directly.
        // Updating the same per-policy request prevents its ceiling from
        // silently clamping a user-selected range below the requested OPP.
        write_optional_cpu_control(
            MI_THERMAL_CPU_LIMITS,
            &mi_thermal_cpu_limit_request(policy, max_mhz),
            "MI thermal CPU limit",
        )?;

        // MT6899 accepts one policy leader plus its minimum and maximum in
        // kHz. This updates only the selected policy; it does not replace the
        // frequency table for either of the other CPU clusters.
        write_optional_cpu_control(
            MTK_POWERHAL_CPU_FREQ,
            &mtk_powerhal_cpu_range_request(policy, min_mhz, max_mhz),
            "MediaTek PowerHAL CPU range",
        )
    };

    let mut actual_min = get_cpu_cluster_live_min_freq(policy);
    let mut actual_max = get_cpu_cluster_live_max_freq(policy);
    for attempt in 0..4 {
        write_vendor_constraints()?;

        // Choose the write order that keeps every intermediate range valid.
        if min_mhz > actual_max {
            write_max()?;
            write_min()?;
        } else if max_mhz < actual_min {
            write_min()?;
            write_max()?;
        } else {
            write_max()?;
            write_min()?;
        }

        // cpufreq writes are synchronous on Rodin, but a short bounded retry
        // also handles vendor policy activity occurring in the same instant.
        std::thread::sleep(Duration::from_millis(if attempt == 0 { 5 } else { 20 }));
        actual_min = read_cpu_cluster_limit(policy, "scaling_min_freq")?;
        actual_max = read_cpu_cluster_limit(policy, "scaling_max_freq")?;

        if actual_min == min_mhz && actual_max == max_mhz {
            return Ok(());
        }
    }

    Err(format!(
        "policy{policy} frequency verify requested {min_mhz}-{max_mhz} MHz, live {actual_min}-{actual_max} MHz"
    ))
}

pub(super) fn apply_cluster_freq_controls(
    policy: i32,
    min_mhz: i32,
    max_mhz: i32,
) -> Result<(), String> {
    let _guard = cpu_freq_apply_lock()
        .lock()
        .map_err(|_| "CPU frequency apply lock poisoned".to_string())?;
    apply_cluster_freq_controls_unlocked(policy, min_mhz, max_mhz)
}

pub(super) fn set_cpu_cluster_min_freq(policy: i32, mhz: i32) -> Result<(), String> {
    let state = persisted_state()
        .lock()
        .ok()
        .map(|state| state.clone())
        .unwrap_or_default();
    let (_, current_max) = effective_cpu_target_range(&state, policy);
    set_cpu_cluster_freq_range(policy, mhz, current_max.max(mhz))
}

pub(super) fn set_cpu_cluster_max_freq(policy: i32, mhz: i32) -> Result<(), String> {
    let state = persisted_state()
        .lock()
        .ok()
        .map(|state| state.clone())
        .unwrap_or_default();
    let (current_min, _) = effective_cpu_target_range(&state, policy);
    set_cpu_cluster_freq_range(policy, current_min.min(mhz), mhz)
}

pub(super) fn set_cpu_cluster_freq_range(
    policy: i32,
    min_mhz: i32,
    max_mhz: i32,
) -> Result<(), String> {
    CPU_FREQ_WRITE_ACK.store(-1, Ordering::Release);
    let state_before = persisted_state()
        .lock()
        .ok()
        .map(|state| state.clone())
        .unwrap_or_default();
    let had_saved_range = persisted_cpu_ranges_active(&state_before);
    let guard = cpu_freq_apply_lock()
        .lock()
        .map_err(|_| "CPU frequency apply lock poisoned".to_string());
    let result = match guard {
        Ok(_guard) => {
            let mut result = validate_cpu_frequency_range(policy, min_mhz, max_mhz)
                .and_then(|_| ensure_cpu_unrestricted_mode_unlocked())
                .and_then(|_| apply_cluster_freq_controls_unlocked(policy, min_mhz, max_mhz));
            if result.is_ok() {
                result = mutate_persisted_state(|state| match policy {
                    0 => {
                        state.cpu_min_freq0 = min_mhz;
                        state.cpu_max_freq0 = max_mhz;
                    }
                    4 => {
                        state.cpu_min_freq4 = min_mhz;
                        state.cpu_max_freq4 = max_mhz;
                    }
                    7 => {
                        state.cpu_min_freq7 = min_mhz;
                        state.cpu_max_freq7 = max_mhz;
                    }
                    _ => {}
                });
            } else if !had_saved_range {
                // The first custom range did not apply. Do not leave the
                // vendor thermal configuration changed for a failed command.
                let _ = restore_cpu_thermal_mode_unlocked();
            }
            result
        }
        Err(error) => Err(error),
    };

    CPU_FREQ_WRITE_ACK.store(if result.is_ok() { 1 } else { 0 }, Ordering::Release);
    result
}

pub(super) fn reset_cpu_cluster_freq_range(policy: i32) -> Result<(), String> {
    CPU_FREQ_WRITE_ACK.store(-1, Ordering::Release);
    let available = cpu_available_frequencies(policy);
    let Some((&min_mhz, &max_mhz)) = available.first().zip(available.last()) else {
        CPU_FREQ_WRITE_ACK.store(0, Ordering::Release);
        return Err(format!("policy{policy} frequency table unavailable"));
    };

    let guard = cpu_freq_apply_lock()
        .lock()
        .map_err(|_| "CPU frequency apply lock poisoned".to_string());
    let result = match guard {
        Ok(_guard) => {
            let state_before = persisted_state()
                .lock()
                .ok()
                .map(|state| state.clone())
                .unwrap_or_default();
            let mut result = if persisted_cpu_ranges_active(&state_before) {
                ensure_cpu_unrestricted_mode_unlocked()
                    .and_then(|_| apply_cluster_freq_controls_unlocked(policy, min_mhz, max_mhz))
            } else {
                apply_cluster_freq_controls_unlocked(policy, min_mhz, max_mhz)
            };
            if result.is_ok() {
                result = mutate_persisted_state(|state| match policy {
                    0 => {
                        state.cpu_min_freq0 = -1;
                        state.cpu_max_freq0 = -1;
                    }
                    4 => {
                        state.cpu_min_freq4 = -1;
                        state.cpu_max_freq4 = -1;
                    }
                    7 => {
                        state.cpu_min_freq7 = -1;
                        state.cpu_max_freq7 = -1;
                    }
                    _ => {}
                });
            }

            if result.is_ok() {
                let state_after = persisted_state()
                    .lock()
                    .ok()
                    .map(|state| state.clone())
                    .unwrap_or_default();
                if !persisted_cpu_ranges_active(&state_after) {
                    restore_cpu_thermal_mode_unlocked()
                } else {
                    Ok(())
                }
            } else {
                result
            }
        }
        Err(error) => Err(error),
    };

    CPU_FREQ_WRITE_ACK.store(if result.is_ok() { 1 } else { 0 }, Ordering::Release);
    result
}

pub(super) static CPU_WRITE_ACK: AtomicI32 = AtomicI32::new(-1);
pub(super) static CPU_FREQ_WRITE_ACK: AtomicI32 = AtomicI32::new(-1);
pub(super) static CPU_THERMAL_MODE_ACK: AtomicI32 = AtomicI32::new(-1);
pub(super) static CORE_CTL_NODE_COUNT: AtomicI32 = AtomicI32::new(0);

fn legacy_gpu_profile_cpu_signature(state: &PersistedState) -> bool {
    let governors = (
        state.cpu0.as_str(),
        state.cpu4.as_str(),
        state.cpu7.as_str(),
    );
    let ranges = (
        state.cpu_min_freq0,
        state.cpu_max_freq0,
        state.cpu_min_freq4,
        state.cpu_max_freq4,
        state.cpu_min_freq7,
        state.cpu_max_freq7,
    );

    match state.perf {
        3 => {
            governors == ("performance", "performance", "performance")
                && ranges == (2100, 2100, 3000, 3000, 3250, 3250)
        }
        1 => {
            governors == ("schedutil", "schedutil", "schedutil")
                && ranges == (300, 2100, 400, 3000, 1000, 3250)
        }
        2 => {
            governors == ("schedutil", "schedutil", "schedutil")
                && ranges == (300, 1400, 400, 1800, 1000, 1800)
        }
        0 => {
            governors == ("sugov_ext", "sugov_ext", "sugov_ext")
                && ranges == (-1, -1, -1, -1, -1, -1)
        }
        _ => false,
    }
}

pub(super) fn migrate_legacy_gpu_profile_cpu_state(state: &mut PersistedState) -> bool {
    if state.gpu_profile_cpu_isolated == 1 {
        return false;
    }

    let reset_legacy_cpu = legacy_gpu_profile_cpu_signature(state);
    if reset_legacy_cpu {
        state.cpu0.clear();
        state.cpu4.clear();
        state.cpu7.clear();
        state.cpu_min_freq0 = -1;
        state.cpu_max_freq0 = -1;
        state.cpu_min_freq4 = -1;
        state.cpu_max_freq4 = -1;
        state.cpu_min_freq7 = -1;
        state.cpu_max_freq7 = -1;
    }

    state.gpu_profile_cpu_isolated = 1;
    reset_legacy_cpu
}

pub(super) fn restore_vendor_cpu_defaults() {
    for policy in [0, 4, 7] {
        if set_cpu_governor(policy, "sugov_ext").is_err() {
            let _ = set_cpu_governor(policy, "schedutil");
        }
    }
    let _ = apply_cluster_freq_controls(0, 300, 2100);
    let _ = apply_cluster_freq_controls(4, 400, 3000);
    let _ = apply_cluster_freq_controls(7, 1000, 3250);
}

pub(super) fn cpu_frequency_drift_status(
    target_min: i32,
    target_max: i32,
    live_min: i32,
    live_max: i32,
) -> i32 {
    if target_min <= 0 || target_max <= 0 {
        -1
    } else if target_min == live_min && target_max == live_max {
        0
    } else {
        1
    }
}
