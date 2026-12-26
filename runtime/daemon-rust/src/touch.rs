use crate::persistence::mutate_persisted_state;
use crate::system_io::read_trimmed;
use crate::{service_control, touch_resampler, vendor_binder};
use std::fs;
use std::fs::OpenOptions;
use std::io::{Read, Seek, SeekFrom, Write};
use std::path::Path;
use std::sync::atomic::{AtomicI32, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::Duration;

pub(super) static TOUCH_STATE: AtomicI32 = AtomicI32::new(-1);
pub(super) static TOUCH_SUSTAINED_RATE: AtomicI32 = AtomicI32::new(-1);
pub(super) static TOUCH_INSTANT_RATE: AtomicI32 = AtomicI32::new(-1);
pub(super) static TOUCH_PANEL: AtomicI32 = AtomicI32::new(0);
pub(super) static TOUCH_CONTROL_PATH: AtomicI32 = AtomicI32::new(0);

pub(super) fn classify_touch_panel_version(version: &str) -> i32 {
    let version = version.to_ascii_lowercase();
    if version.contains("goodix") || version.contains("gdix") || version.contains("gt9916") {
        1
    } else if version.contains("focal") || version.contains("fts") || version.contains("ft3683") {
        2
    } else {
        0
    }
}

pub(super) fn touch_panel_code() -> i32 {
    let version = fs::read_to_string("/proc/tp_fw_version").unwrap_or_default();
    let detected = classify_touch_panel_version(&version);
    if detected != 0 {
        detected
    } else if Path::new("/sys/devices/platform/goodix_ts.0").exists() {
        1
    } else {
        0
    }
}

#[derive(Clone, Copy, Debug)]
struct TouchThpLayout {
    pid: u32,
    configured_rate_addr: u64,
    current_rate_addr: u64,
}

pub(super) fn touch_service_pid() -> Option<u32> {
    let entries = fs::read_dir("/proc").ok()?;
    for entry in entries.flatten() {
        let Ok(pid) = entry.file_name().to_string_lossy().parse::<u32>() else {
            continue;
        };
        let Ok(cmdline) = fs::read(format!("/proc/{pid}/cmdline")) else {
            continue;
        };
        let process_name = cmdline.split(|byte| *byte == 0).next().unwrap_or_default();
        if process_name == b"vendor.xiaomi.hw.touchfeature-service"
            || process_name.ends_with(b"/vendor.xiaomi.hw.touchfeature-service")
        {
            return Some(pid);
        }
    }
    None
}

fn parse_proc_map_range(line: &str) -> Option<(u64, u64, &str, u64)> {
    let mut fields = line.split_whitespace();
    let range = fields.next()?;
    let permissions = fields.next()?;
    let file_offset = u64::from_str_radix(fields.next()?, 16).ok()?;
    let (start, end) = range.split_once('-')?;
    Some((
        u64::from_str_radix(start, 16).ok()?,
        u64::from_str_radix(end, 16).ok()?,
        permissions,
        file_offset,
    ))
}

fn read_u16_from_slice(bytes: &[u8], offset: usize) -> Option<u16> {
    let raw: [u8; 2] = bytes.get(offset..offset + 2)?.try_into().ok()?;
    Some(u16::from_le_bytes(raw))
}

pub(super) fn find_touch_thp_config_offset(bytes: &[u8]) -> Option<usize> {
    // Both Rodin panel variants use libtouchreport_hal.so and the same THP
    // timing block. Match all three vendor timing pairs instead of relying on
    // one firmware build's absolute virtual address.
    if bytes.len() < 0x38 {
        return None;
    }

    for offset in (0..=bytes.len() - 0x38).step_by(2) {
        let configured_super_rate = read_u16_from_slice(bytes, offset + 0x28)?;
        if read_u16_from_slice(bytes, offset) == Some(135)
            && read_u16_from_slice(bytes, offset + 0x04) == Some(135)
            && read_u16_from_slice(bytes, offset + 0x18) == Some(240)
            && read_u16_from_slice(bytes, offset + 0x1c) == Some(240)
            && read_u16_from_slice(bytes, offset + 0x24) == Some(240)
            && matches!(configured_super_rate, 240 | 480 | 500 | 600 | 650 | 1000)
        {
            return Some(offset);
        }
    }
    None
}

fn locate_touch_thp_layout() -> Result<TouchThpLayout, String> {
    let pid = touch_service_pid().ok_or("Rodin touch service process not found")?;
    let maps = fs::read_to_string(format!("/proc/{pid}/maps"))
        .map_err(|e| format!("touch service maps: {e}"))?;
    let library_base = maps
        .lines()
        .find_map(|line| {
            if !line.contains("libtouchreport_hal.so") {
                return None;
            }
            let (start, _, _, file_offset) = parse_proc_map_range(line)?;
            (file_offset == 0).then_some(start)
        })
        .ok_or("libtouchreport_hal.so is not mapped")?;

    let mut memory = fs::OpenOptions::new()
        .read(true)
        .open(format!("/proc/{pid}/mem"))
        .map_err(|e| format!("touch service memory: {e}"))?;

    for line in maps.lines() {
        let Some((start, end, permissions, _)) = parse_proc_map_range(line) else {
            continue;
        };
        let length = end.saturating_sub(start);
        if !permissions.starts_with("rw")
            || start < library_base
            || start >= library_base.saturating_add(0x10_0000)
            || !(0x38..=0x20_0000).contains(&length)
        {
            continue;
        }

        let mut bytes = vec![0u8; length as usize];
        if memory.seek(SeekFrom::Start(start)).is_err() || memory.read_exact(&mut bytes).is_err() {
            continue;
        }
        if let Some(offset) = find_touch_thp_config_offset(&bytes) {
            let block_addr = start + offset as u64;
            return Ok(TouchThpLayout {
                pid,
                configured_rate_addr: block_addr + 0x28,
                current_rate_addr: block_addr + 0x30,
            });
        }
    }

    Err("Rodin THP timing block not found".into())
}

fn read_touch_thp_rate(layout: TouchThpLayout, address: u64) -> Result<u16, String> {
    let mut memory = fs::OpenOptions::new()
        .read(true)
        .open(format!("/proc/{}/mem", layout.pid))
        .map_err(|e| format!("touch service memory: {e}"))?;
    memory
        .seek(SeekFrom::Start(address))
        .map_err(|e| format!("touch rate seek: {e}"))?;
    let mut raw = [0u8; 2];
    memory
        .read_exact(&mut raw)
        .map_err(|e| format!("touch rate read: {e}"))?;
    Ok(u16::from_le_bytes(raw))
}

fn write_touch_thp_rate(rate: u16) -> Result<TouchThpLayout, String> {
    if !matches!(rate, 240 | 480) {
        return Err(format!("unsupported Rodin THP rate {rate}"));
    }

    let layout = locate_touch_thp_layout()?;
    if service_control::original("touch.thp_rate").is_none() {
        let original = read_touch_thp_rate(layout, layout.configured_rate_addr)?;
        service_control::remember("touch.thp_rate", serde_json::json!(original))?;
    }
    let mut memory = fs::OpenOptions::new()
        .read(true)
        .write(true)
        .open(format!("/proc/{}/mem", layout.pid))
        .map_err(|e| format!("touch service memory write: {e}"))?;
    memory
        .seek(SeekFrom::Start(layout.configured_rate_addr))
        .map_err(|e| format!("touch rate seek: {e}"))?;
    memory
        .write_all(&rate.to_le_bytes())
        .map_err(|e| format!("touch rate write: {e}"))?;

    let configured = read_touch_thp_rate(layout, layout.configured_rate_addr)?;
    if configured == rate {
        Ok(layout)
    } else {
        Err(format!(
            "THP configuration verify failed: requested {rate}, read {configured}"
        ))
    }
}

fn touch_profile_locked_rate(profile: i32) -> Option<u16> {
    match profile {
        1 => Some(240),
        2 | 3 => Some(480),
        _ => None,
    }
}

fn touch_profile_rates(profile: i32) -> (i32, i32) {
    match profile {
        1 => (240, 0),  // Native 240 Hz; whole-ms testers show about 250.
        2 => (480, 0),  // Native 480 Hz; whole-ms testers show about 500.
        3 => (1000, 0), // One-millisecond Android output cadence.
        _ => (-1, -1),
    }
}

fn goodix_report_rate_hz() -> Option<u16> {
    let raw = fs::read_to_string("/sys/devices/platform/goodix_ts.0/switch_report_rate").ok()?;
    let normalized = raw.trim().to_ascii_lowercase();
    if normalized == "0" || normalized.contains("240hz") {
        Some(240)
    } else if normalized == "1" || normalized.contains("480hz") {
        Some(480)
    } else {
        None
    }
}

pub(super) fn touch_profile_is_live(profile: i32) -> bool {
    let Some(expected_rate) = touch_profile_locked_rate(profile) else {
        return false;
    };
    let panel = touch_panel_code();
    let native_matches = if vendor_binder::touch_available() {
        let thp_matches = locate_touch_thp_layout()
            .and_then(|layout| read_touch_thp_rate(layout, layout.current_rate_addr))
            .map(|rate| rate == expected_rate)
            .unwrap_or(false);
        thp_matches && (panel != 1 || goodix_report_rate_hz() == Some(expected_rate))
    } else if panel == 1 {
        goodix_report_rate_hz() == Some(expected_rate)
    } else {
        false
    };
    let resampler_matches = if profile == 3 {
        touch_resampler::ready_hz() == 1000
    } else {
        touch_resampler::ready_hz() == 0
    };
    native_matches && resampler_matches
}

type TouchHalStep = (i32, i32, bool);

pub(super) fn touch_hal_profile_sequence(profile: i32) -> Result<&'static [TouchHalStep], String> {
    // These are Xiaomi TouchFeature HAL modes, not calls into the HyperOS
    // Game Turbo application. The HAL lives in Rodin's vendor/ODM stack and
    // abstracts both supported Goodix and FocalTech panels.
    //
    // mode 0: game mode; 1: active mode; 2-6: response calibration;
    // 7: orientation; 202: super report path; 10001-10004: vendor Super Touch.
    // Super-report commands are deliberately last so a subsequent game-mode
    // write cannot return the report pipeline to its 240 Hz base path.
    // Native 240 and native 480 must remain separate transactions. Rodin's
    // mode-2 value 99 is the vendor high-sensitivity latch for the 240 Hz path:
    // the HAL normalizes its public readback to 4, but omitting the latch makes
    // the panel deliver only about 135 Hz while still claiming 240 Hz. The
    // 480 Hz super-report path uses the ordinary response calibration instead.
    let sequence: &'static [TouchHalStep] = match profile {
        0 => &[
            (10001, 0, false),
            (10002, 0, false),
            (10003, 0, false),
            (10004, 0, false),
            (202, 0, true),
            (0, 0, true),
            (1, 0, true),
            (2, 3, false),
            (3, 2, false),
            (4, 2, false),
            (5, 2, false),
            (6, 2, false),
            (7, 0, false),
        ],
        1 => &[
            (10001, 0, false),
            (10002, 0, false),
            (10003, 0, false),
            (10004, 0, false),
            (0, 1, true),
            (1, 1, true),
            (2, 99, true),
            (3, 4, false),
            (4, 4, false),
            (5, 4, false),
            (6, 0, false),
            (7, 0, false),
            (202, 1, true),
        ],
        2 => &[
            (10001, 0, false),
            (10002, 0, false),
            (10003, 0, false),
            (10004, 0, false),
            (0, 1, true),
            (1, 1, true),
            (2, 4, false),
            (3, 4, false),
            (4, 4, false),
            (5, 4, false),
            (6, 0, false),
            (7, 0, false),
            (202, 1, true),
        ],
        3 => &[
            (0, 1, true),
            (1, 1, true),
            (2, 4, false),
            (3, 4, false),
            (4, 4, false),
            (5, 4, false),
            (6, 0, false),
            (7, 0, false),
            (10002, 1, false),
            (10003, 1, false),
            (10004, 2, false),
            (202, 1, true),
            (10001, 1, true),
        ],
        _ => return Err("invalid touch profile".into()),
    };

    Ok(sequence)
}

pub(super) fn apply_touch_hal_profile(profile: i32) -> Result<(), String> {
    let sequence = touch_hal_profile_sequence(profile)?;

    let mut failed_required = Vec::new();
    for &(mode, value, required) in sequence {
        if !vendor_binder::set_touch_mode(0, mode, value) && required {
            failed_required.push(mode);
        }
    }

    if failed_required.is_empty() {
        Ok(())
    } else {
        Err(format!(
            "touch HAL rejected required modes {:?}",
            failed_required
        ))
    }
}

fn apply_touch_driver_fallback(profile: i32, panel: i32) -> Result<(), String> {
    // The generic HAL is the all-panel route. This fallback keeps 240/480
    // control available on Goodix-based ported ROMs that omit the HAL service.
    // FocalTech does not expose an equivalent writable report-rate sysfs node.
    if profile == 0 {
        return Ok(());
    }

    if panel != 1 {
        return Err("Rodin TouchFeature HAL unavailable for this panel".into());
    }

    if !matches!(profile, 1 | 2) {
        return Err("this touch profile requires the Rodin vendor touch HAL".into());
    }

    let value = if profile == 1 { "0" } else { "1" };
    service_control::write(
        "/sys/devices/platform/goodix_ts.0/switch_report_rate",
        value,
    )
    .map_err(|e| format!("Goodix report-rate fallback: {e}"))?;

    let expected = if profile == 1 { 240 } else { 480 };
    for attempt in 0..=4 {
        if attempt > 0 {
            std::thread::sleep(Duration::from_millis(20));
        }
        if goodix_report_rate_hz() == Some(expected) {
            return Ok(());
        }
    }
    Err(format!(
        "Goodix report-rate verify failed: requested {expected}, live {:?}",
        goodix_report_rate_hz()
    ))
}

pub(super) fn set_touch_profile(profile: i32) -> Result<(), String> {
    if profile == 0 {
        return release_touch_control();
    }
    if !(1..=3).contains(&profile) {
        return Err("invalid touch profile".into());
    }
    let _guard = touch_profile_apply_lock()
        .lock()
        .map_err(|_| "touch profile apply lock poisoned".to_string())?;
    apply_touch_profile_locked(profile)
}

pub(super) fn apply_touch_profile_locked(profile: i32) -> Result<(), String> {
    service_control::remember("touch.hal", serde_json::json!(true))?;

    TOUCH_APPLY_ACK.store(0, Ordering::Release);
    // Stop custom output while the Xiaomi pipeline is being reconfigured.
    // The worker closes only Rodin's duplicated writer; the vendor service and
    // physical touch path continue normally.
    let _ = touch_resampler::set_target_hz(0);
    let panel = touch_panel_code();
    let control_path = if vendor_binder::touch_available() {
        let resampled = profile == 3;
        let vendor_profile = if resampled { 2 } else { profile };
        let locked_rate = touch_profile_locked_rate(profile);
        let layout_and_expected_rate = locked_rate
            .map(write_touch_thp_rate)
            .transpose()?
            .map(|layout| (layout, locked_rate.unwrap_or_default()));
        apply_touch_hal_profile(vendor_profile)?;

        if let Some((layout, expected_rate)) = layout_and_expected_rate {
            let mut actual = 0u16;
            for attempt in 0..=3 {
                if attempt > 0 {
                    std::thread::sleep(Duration::from_millis(25));
                }
                actual = read_touch_thp_rate(layout, layout.current_rate_addr)?;
                if actual == expected_rate {
                    break;
                }
                if (1..3).contains(&attempt) {
                    apply_touch_hal_profile(vendor_profile)?;
                }
            }
            if actual != expected_rate {
                return Err(format!(
                    "THP runtime verify failed: requested {expected_rate}, active {actual}"
                ));
            }
        }

        // Goodix exposes a separate driver latch in addition to Xiaomi's THP
        // timing block. Apply it last so the HAL sequence cannot silently
        // return the physical panel source to 240 Hz after reporting success.
        if panel == 1 {
            apply_touch_driver_fallback(if profile == 3 { 2 } else { profile }, panel)?;
        }

        if resampled {
            // Keep the native Xiaomi path at 480 Hz and deliver a precise
            // one-millisecond Android event stream through the same handle.
            touch_resampler::set_target_hz(1000)?;
            3
        } else {
            1
        }
    } else {
        apply_touch_driver_fallback(profile, panel)?;
        2
    };

    let (sustained_rate, instant_rate) = touch_profile_rates(profile);
    let _ = service_control::write("/proc/touch_boost/enable", "1");

    mutate_persisted_state(|s| s.touch = profile).inspect_err(|_| {
        TOUCH_APPLY_ACK.store(0, Ordering::Release);
    })?;

    TOUCH_STATE.store(profile, Ordering::Release);
    TOUCH_SUSTAINED_RATE.store(sustained_rate, Ordering::Release);
    TOUCH_INSTANT_RATE.store(instant_rate, Ordering::Release);
    TOUCH_PANEL.store(panel, Ordering::Release);
    TOUCH_CONTROL_PATH.store(control_path, Ordering::Release);
    TOUCH_APPLY_ACK.store(1, Ordering::Release);
    Ok(())
}

fn release_touch_control() -> Result<(), String> {
    let _guard = touch_profile_apply_lock()
        .lock()
        .map_err(|_| "touch profile apply lock poisoned")?;
    touch_resampler::set_target_hz(0)?;
    let originals = service_control::originals();
    let mut released = Vec::new();
    if service_control::original("touch.hal").is_some() && vendor_binder::touch_available() {
        // Release game/super-report requests once, not on every wake or boot.
        apply_touch_hal_profile(0)?;
    }
    if let Some(rate) = service_control::original("touch.thp_rate").and_then(|v| v.as_u64()) {
        let layout = locate_touch_thp_layout()?;
        let mut memory = OpenOptions::new()
            .read(true)
            .write(true)
            .open(format!("/proc/{}/mem", layout.pid))
            .map_err(|e| e.to_string())?;
        memory
            .seek(SeekFrom::Start(layout.configured_rate_addr))
            .map_err(|e| e.to_string())?;
        memory
            .write_all(&(rate as u16).to_le_bytes())
            .map_err(|e| e.to_string())?;
        if read_touch_thp_rate(layout, layout.configured_rate_addr)? != rate as u16 {
            return Err("OEM touch timing readback mismatch".into());
        }
    }
    for (key, value) in originals {
        let touch_node = key == "/proc/touch_boost/enable"
            || key == "/sys/devices/platform/goodix_ts.0/switch_report_rate";
        if touch_node {
            let original = value.as_str().ok_or("invalid original touch node")?;
            fs::write(&key, original).map_err(|e| format!("restore {key}: {e}"))?;
            let actual = read_trimmed(&key)?;
            if service_control::normalized_original(Path::new(&key), &actual) != original {
                return Err(format!("OEM touch readback mismatch: {key}"));
            }
        }
        if touch_node || matches!(key.as_str(), "touch.hal" | "touch.thp_rate") {
            released.push(key);
        }
    }
    mutate_persisted_state(|state| state.touch = -1)?;
    service_control::forget(&released)?;
    TOUCH_STATE.store(-1, Ordering::Release);
    TOUCH_SUSTAINED_RATE.store(-1, Ordering::Release);
    TOUCH_INSTANT_RATE.store(-1, Ordering::Release);
    TOUCH_CONTROL_PATH.store(0, Ordering::Release);
    TOUCH_APPLY_ACK.store(-1, Ordering::Release);
    Ok(())
}

pub(super) static TOUCH_APPLY_ACK: AtomicI32 = AtomicI32::new(-1);

static TOUCH_PROFILE_APPLY_LOCK: OnceLock<Mutex<()>> = OnceLock::new();

pub(super) fn touch_profile_apply_lock() -> &'static Mutex<()> {
    TOUCH_PROFILE_APPLY_LOCK.get_or_init(|| Mutex::new(()))
}

/// Restore the captured OEM timing, including values outside fixed-rate presets.
pub(super) fn restore_touch_timing(rate: u16) -> Result<(), String> {
    let layout = locate_touch_thp_layout()?;
    let mut memory = OpenOptions::new()
        .read(true)
        .write(true)
        .open(format!("/proc/{}/mem", layout.pid))
        .map_err(|e| e.to_string())?;
    memory
        .seek(SeekFrom::Start(layout.configured_rate_addr))
        .map_err(|e| e.to_string())?;
    memory
        .write_all(&(rate).to_le_bytes())
        .map_err(|e| e.to_string())?;
    if read_touch_thp_rate(layout, layout.configured_rate_addr)? != rate {
        return Err("original timing readback mismatch".into());
    }
    Ok(())
}
