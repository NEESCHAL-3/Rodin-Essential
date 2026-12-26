use crate::cpu::policy_governor;
use crate::persistence::{mutate_persisted_state, persisted_state};
use crate::service_control;
use crate::system_io::{list_contains, read_trimmed, valid_sysfs_option};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command as ProcessCommand;

fn scheduler_name(path: &Path) -> Option<String> {
    let raw = read_trimmed(path).ok()?;
    if let (Some(a), Some(b)) = (raw.find('['), raw.find(']'))
        && b > a + 1
    {
        return Some(raw[a + 1..b].to_string());
    }
    None
}

pub(super) fn ufs_scheduler_paths() -> Vec<PathBuf> {
    let mut paths = Vec::new();
    let Ok(entries) = fs::read_dir("/sys/block") else {
        return paths;
    };

    for entry in entries.flatten() {
        let name = entry.file_name();
        let name = name.to_string_lossy();
        if !name.starts_with("sd") {
            continue;
        }

        let device = entry.path().join("device");
        let is_ufs = fs::canonicalize(&device)
            .ok()
            .map(|path| path.to_string_lossy().contains("ufshci"))
            .unwrap_or(false);
        if !is_ufs {
            continue;
        }

        let scheduler = entry.path().join("queue/scheduler");
        if scheduler.is_file() {
            paths.push(scheduler);
        }
    }

    paths.sort();
    paths
}

pub(super) fn io_scheduler() -> String {
    let mut active: Option<String> = None;
    for path in ufs_scheduler_paths() {
        let Some(current) = scheduler_name(&path) else {
            return "unknown".into();
        };
        if active.as_ref().is_some_and(|value| value != &current) {
            return "mixed".into();
        }
        active = Some(current);
    }
    active.unwrap_or_else(|| "unknown".into())
}

pub(super) fn available_sysfs_options(raw: &str) -> std::collections::BTreeSet<String> {
    raw.split_whitespace()
        .map(|option| option.trim_matches(&['[', ']'][..]))
        .filter(|option| valid_sysfs_option(option))
        .map(str::to_owned)
        .collect()
}

pub(super) fn common_ufs_schedulers(paths: &[PathBuf]) -> std::collections::BTreeSet<String> {
    let mut common: Option<std::collections::BTreeSet<String>> = None;

    for path in paths {
        let options = read_trimmed(path)
            .map(|raw| available_sysfs_options(&raw))
            .unwrap_or_default();

        common = Some(match common {
            Some(previous) => previous.intersection(&options).cloned().collect(),
            None => options,
        });
    }

    common.unwrap_or_default()
}

pub(super) fn tuning_capabilities_json() -> serde_json::Value {
    use serde_json::json;

    let mut cpu = serde_json::Map::new();
    let mut active_cpu = serde_json::Map::new();

    for policy in [0, 4, 7] {
        let path =
            format!("/sys/devices/system/cpu/cpufreq/policy{policy}/scaling_available_governors");

        let governors = read_trimmed(&path)
            .map(|raw| available_sysfs_options(&raw))
            .unwrap_or_default();

        cpu.insert(policy.to_string(), json!(governors));
        active_cpu.insert(policy.to_string(), json!(policy_governor(policy)));
    }

    let paths = ufs_scheduler_paths();
    let schedulers = common_ufs_schedulers(&paths);

    json!({
        "cpu": cpu,
        "io": schedulers,
        "active": {
            "cpu": active_cpu,
            "io": io_scheduler()
        }
    })
}

pub(super) fn set_io_scheduler(scheduler: &str) -> Result<(), String> {
    if !valid_sysfs_option(scheduler) {
        return Err("invalid io scheduler request".into());
    }

    let paths = ufs_scheduler_paths();
    if paths.is_empty() {
        return Err("no UFS scheduler nodes detected".into());
    }

    for path in &paths {
        if !list_contains(path.to_string_lossy().as_ref(), scheduler) {
            return Err(format!(
                "scheduler {scheduler} not available on {}",
                path.display()
            ));
        }
    }

    for path in &paths {
        service_control::write(path, format!("{scheduler}\n"))
            .map_err(|error| format!("write {}: {error}", path.display()))?;
        let actual = scheduler_name(path).unwrap_or_else(|| "unknown".into());
        if actual != scheduler {
            return Err(format!(
                "scheduler verify {} expected {scheduler}, read {actual}",
                path.display()
            ));
        }
    }

    Ok(())
}

// ZRAM & MEMORY TUNING HELPERS

pub(super) fn zram_get_disksize_mb() -> i32 {
    if let Ok(raw) = fs::read_to_string("/sys/block/zram0/disksize")
        && let Ok(bytes) = raw.trim().parse::<u64>()
    {
        return (bytes / (1024 * 1024)) as i32;
    }
    0
}

pub(super) fn zram_get_swappiness() -> i32 {
    if let Ok(raw) = fs::read_to_string("/proc/sys/vm/swappiness")
        && let Ok(v) = raw.trim().parse::<i32>()
    {
        return v;
    }
    100
}

pub(super) fn zram_get_algorithm() -> String {
    if let Ok(raw) = fs::read_to_string("/sys/block/zram0/comp_algorithm") {
        for token in raw.split_whitespace() {
            if token.starts_with('[') && token.ends_with(']') {
                return token[1..token.len() - 1].to_string();
            }
        }
    }
    "lz4".to_string()
}

pub(super) struct ZramMmStat {
    pub(super) orig_data_mb: i32,
    pub(super) compr_data_mb: i32,
    pub(super) mem_used_mb: i32,
}

pub(super) fn zram_get_mm_stat() -> ZramMmStat {
    if let Ok(raw) = fs::read_to_string("/sys/block/zram0/mm_stat") {
        let parts: Vec<&str> = raw.split_whitespace().collect();
        if parts.len() >= 3 {
            let orig = parts[0].parse::<u64>().unwrap_or(0) / (1024 * 1024);
            let compr = parts[1].parse::<u64>().unwrap_or(0) / (1024 * 1024);
            let used = parts[2].parse::<u64>().unwrap_or(0) / (1024 * 1024);
            return ZramMmStat {
                orig_data_mb: orig as i32,
                compr_data_mb: compr as i32,
                mem_used_mb: used as i32,
            };
        }
    }
    ZramMmStat {
        orig_data_mb: 0,
        compr_data_mb: 0,
        mem_used_mb: 0,
    }
}

pub(super) fn set_zram_size(size_mb: i32) -> Result<(), String> {
    capture_zram_originals()?;
    if !(0..=32768).contains(&size_mb) {
        return Err("invalid ZRAM size".to_string());
    }

    // 1. Drop pagecache to relieve RAM before swapoff
    let _ = service_control::write("/proc/sys/vm/drop_caches", "3");

    // 2. swapoff /dev/block/zram0
    let _ = ProcessCommand::new("/system/bin/swapoff")
        .arg("/dev/block/zram0")
        .output();

    // 3. Reset zram
    service_control::write("/sys/block/zram0/reset", "1")
        .map_err(|e| format!("zram reset failed: {e}"))?;

    // 3.5. Reapply configured compression algorithm before setting disksize!
    let target_alg = persisted_state()
        .lock()
        .ok()
        .map(|s| {
            if !s.zram_algorithm.is_empty() {
                s.zram_algorithm.clone()
            } else {
                "lz4".to_string()
            }
        })
        .unwrap_or_else(|| "lz4".to_string());
    service_control::write("/sys/block/zram0/comp_algorithm", &target_alg)
        .map_err(|e| format!("zram compression restore failed: {e}"))?;
    if zram_get_algorithm() != target_alg {
        return Err(format!(
            "zram compression verify failed: requested {target_alg}, live {}",
            zram_get_algorithm()
        ));
    }

    if size_mb == 0 {
        mutate_persisted_state(|state| {
            state.zram_size_mb = 0;
        })?;
        return Ok(());
    }

    // 4. Write new disksize
    let bytes = (size_mb as u64) * 1024 * 1024;
    service_control::write("/sys/block/zram0/disksize", bytes.to_string())
        .map_err(|e| format!("zram disksize failed: {e}"))?;
    if zram_get_disksize_mb() != size_mb {
        return Err(format!(
            "zram disksize verify failed: requested {size_mb} MiB, live {} MiB",
            zram_get_disksize_mb()
        ));
    }

    // 5. mkswap
    let mkswap_res = ProcessCommand::new("/system/bin/mkswap")
        .arg("/dev/block/zram0")
        .output()
        .map_err(|e| format!("mkswap failed: {e}"))?;

    if !mkswap_res.status.success() {
        return Err("mkswap failed".to_string());
    }

    // 6. swapon
    let swapon_res = ProcessCommand::new("/system/bin/swapon")
        .args(["-p", "32758", "/dev/block/zram0"])
        .output()
        .map_err(|e| format!("swapon failed to start: {e}"))?;

    if !swapon_res.status.success() {
        let fallback = ProcessCommand::new("/system/bin/swapon")
            .arg("/dev/block/zram0")
            .output()
            .map_err(|e| format!("swapon fallback failed to start: {e}"))?;
        if !fallback.status.success() {
            return Err(format!(
                "swapon failed: {}",
                String::from_utf8_lossy(&fallback.stderr).trim()
            ));
        }
    }

    mutate_persisted_state(|state| {
        state.zram_size_mb = size_mb;
    })?;

    Ok(())
}

pub(super) fn set_zram_algorithm(alg: &str) -> Result<(), String> {
    capture_zram_originals()?;
    let alg = alg.trim();
    if !matches!(alg, "lz4" | "zstd" | "lzo-rle" | "lzo") {
        return Err("unsupported compression algorithm".to_string());
    }

    let current_size_mb = zram_get_disksize_mb();

    let _ = service_control::write("/proc/sys/vm/drop_caches", "3");
    let _ = ProcessCommand::new("/system/bin/swapoff")
        .arg("/dev/block/zram0")
        .output();

    service_control::write("/sys/block/zram0/reset", "1")
        .map_err(|e| format!("zram reset failed: {e}"))?;

    service_control::write("/sys/block/zram0/comp_algorithm", alg)
        .map_err(|e| format!("comp_algorithm failed: {e}"))?;
    if zram_get_algorithm() != alg {
        return Err(format!(
            "comp_algorithm verify failed: requested {alg}, live {}",
            zram_get_algorithm()
        ));
    }

    if current_size_mb > 0 {
        let bytes = (current_size_mb as u64) * 1024 * 1024;
        service_control::write("/sys/block/zram0/disksize", bytes.to_string())
            .map_err(|e| format!("zram disksize restore failed: {e}"))?;
        if zram_get_disksize_mb() != current_size_mb {
            return Err(format!(
                "zram disksize restore verify failed: requested {current_size_mb} MiB, live {} MiB",
                zram_get_disksize_mb()
            ));
        }
        let mkswap = ProcessCommand::new("/system/bin/mkswap")
            .arg("/dev/block/zram0")
            .output()
            .map_err(|e| format!("mkswap failed to start: {e}"))?;
        if !mkswap.status.success() {
            return Err(format!(
                "mkswap failed: {}",
                String::from_utf8_lossy(&mkswap.stderr).trim()
            ));
        }
        let swapon = ProcessCommand::new("/system/bin/swapon")
            .args(["-p", "32758", "/dev/block/zram0"])
            .output()
            .map_err(|e| format!("swapon failed to start: {e}"))?;
        if !swapon.status.success() {
            return Err(format!(
                "swapon failed: {}",
                String::from_utf8_lossy(&swapon.stderr).trim()
            ));
        }
    }

    mutate_persisted_state(|state| {
        state.zram_algorithm = alg.to_string();
    })?;

    Ok(())
}

pub(super) fn set_zram_swappiness(val: i32) -> Result<(), String> {
    if !(0..=200).contains(&val) {
        return Err("invalid swappiness value (0-200)".to_string());
    }

    service_control::write("/proc/sys/vm/swappiness", val.to_string())
        .map_err(|e| format!("swappiness write failed: {e}"))?;
    if zram_get_swappiness() != val {
        return Err(format!(
            "swappiness verify failed: requested {val}, live {}",
            zram_get_swappiness()
        ));
    }

    mutate_persisted_state(|state| {
        state.zram_swappiness = val;
    })?;

    Ok(())
}

pub(super) fn compact_zram() -> Result<(), String> {
    service_control::write("/sys/block/zram0/compact", "1")
        .map_err(|e| format!("compact failed: {e}"))?;
    Ok(())
}

// MALI GPU & MEDIATEK GED HELPERS

fn capture_zram_originals() -> Result<(), String> {
    service_control::remember(
        "zram.original",
        serde_json::json!({
            "size": zram_get_disksize_mb(), "algorithm": zram_get_algorithm(),
            "swappiness": zram_get_swappiness()
        }),
    )
}
