use crate::persistence::{PersistedState, mutate_persisted_state, persisted_state};
use crate::system_io::run_process_with_timeout;
use crate::{service_control, vendor_binder};
use std::fs;
use std::sync::atomic::{AtomicI32, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::Duration;

pub(super) static DISPLAY_COLOR_STATE: AtomicI32 = AtomicI32::new(-1);
pub(super) static DISPLAY_TEMP_STATE: AtomicI32 = AtomicI32::new(-1);
pub(super) static DISPLAY_SUNLIGHT_STATE: AtomicI32 = AtomicI32::new(-1);
pub(super) static DISPLAY_SILKY_STATE: AtomicI32 = AtomicI32::new(-1);
pub(super) static DISPLAY_VIDEO_STATE: AtomicI32 = AtomicI32::new(-1);
pub(super) static DISPLAY_DOLBY_STATE: AtomicI32 = AtomicI32::new(-1);

pub(super) fn display_mode_apply_lock() -> &'static Mutex<()> {
    static LOCK: OnceLock<Mutex<()>> = OnceLock::new();
    LOCK.get_or_init(|| Mutex::new(()))
}

pub(super) fn set_display_color(mode: i32) -> Result<(), String> {
    let _guard = display_mode_apply_lock()
        .lock()
        .map_err(|_| "display mode lock poisoned")?;
    apply_display_color_locked(mode)
}

pub(super) fn apply_display_color_locked(mode: i32) -> Result<(), String> {
    if mode == -1 {
        // Do not guess a ROM's colour mode by forcing Vivid or Original.
        // The HAL has no portable ownership-release/get-original transaction.
        // Relinquish persistence so the ROM can own future colour changes.
        mutate_persisted_state(|state| state.display_color = -1)?;
        DISPLAY_COLOR_STATE.store(-1, Ordering::Release);
        DISPLAY_APPLY_ACK.store(-1, Ordering::Release);
        return Ok(());
    }
    service_control::remember("display.hal", serde_json::json!(true))?;
    let case_id = match mode {
        0 => 2,
        1 => 0,
        2 => 1,
        _ => return Err("invalid display color mode".into()),
    };
    if !vendor_binder::set_display_feature(case_id, 2, 255) {
        DISPLAY_APPLY_ACK.store(0, Ordering::Release);
        return Err("display HAL color transaction failed".into());
    }
    DISPLAY_COLOR_STATE.store(mode, Ordering::Release);
    mutate_persisted_state(|s| s.display_color = mode)?;
    DISPLAY_APPLY_ACK.store(1, Ordering::Release);
    Ok(())
}

pub(super) fn set_display_temp(mode: i32) -> Result<(), String> {
    let _guard = display_mode_apply_lock()
        .lock()
        .map_err(|_| "display mode lock poisoned")?;
    apply_display_temp_locked(mode)
}

pub(super) fn apply_display_temp_locked(mode: i32) -> Result<(), String> {
    if mode == -1 {
        mutate_persisted_state(|state| state.display_temp = -1)?;
        DISPLAY_TEMP_STATE.store(-1, Ordering::Release);
        DISPLAY_APPLY_ACK.store(-1, Ordering::Release);
        return Ok(());
    }
    service_control::remember("display.hal", serde_json::json!(true))?;
    if !matches!(mode, 1..=3) {
        return Err("invalid display temperature".into());
    }
    if !vendor_binder::set_display_feature(23, mode, 255) {
        DISPLAY_APPLY_ACK.store(0, Ordering::Release);
        return Err("display HAL temperature transaction failed".into());
    }
    DISPLAY_TEMP_STATE.store(mode, Ordering::Release);
    mutate_persisted_state(|s| s.display_temp = mode)?;
    DISPLAY_APPLY_ACK.store(1, Ordering::Release);
    Ok(())
}

pub(super) fn set_display_toggle(
    case_id: i32,
    enabled: bool,
    state: &AtomicI32,
) -> Result<(), String> {
    service_control::remember("display.hal", serde_json::json!(true))?;
    let val = if enabled { 1 } else { 0 };
    if !vendor_binder::set_display_feature(case_id, val, 255) {
        DISPLAY_APPLY_ACK.store(0, Ordering::Release);
        return Err(format!("display HAL feature {case_id} transaction failed"));
    }
    state.store(val, Ordering::Release);
    mutate_persisted_state(|s| match case_id {
        57 => s.silky = val,
        27 => s.video = val,
        44 => s.dolby = val,
        _ => {}
    })?;
    DISPLAY_APPLY_ACK.store(1, Ordering::Release);
    Ok(())
}

pub(super) static DISPLAY_APPLY_ACK: AtomicI32 = AtomicI32::new(-1);

pub(super) static DISPLAY_WIDTH: AtomicI32 = AtomicI32::new(-1);
pub(super) static DISPLAY_HEIGHT: AtomicI32 = AtomicI32::new(-1);
pub(super) static DISPLAY_DENSITY: AtomicI32 = AtomicI32::new(-1);
pub(super) static DISPLAY_NATIVE_DENSITY: AtomicI32 = AtomicI32::new(-1);
pub(super) static DISPLAY_HZ_X10: AtomicI32 = AtomicI32::new(-1);
pub(super) static DISPLAY_MAX_HZ_X10: AtomicI32 = AtomicI32::new(-1);

pub(super) fn expert_value_range(channel: i32) -> Option<(i32, i32)> {
    match channel {
        1..=3 => Some((0, 255)),
        4 => Some((0, 255)),
        5 => Some((-40, 50)),
        6 => Some((-240, 255)),
        7 => Some((0, 100)),
        8 => Some((254, 270)),
        _ => None,
    }
}

pub(super) fn set_expert_gamut(gamut: i32) -> Result<(), String> {
    service_control::remember("display.hal", serde_json::json!(true))?;
    if !matches!(gamut, 1..=3) {
        return Err("invalid expert gamut".into());
    }

    let display_color = persisted_state()
        .lock()
        .ok()
        .map(|state| state.display_color)
        .unwrap_or(-1);

    if display_color != 0 {
        return Err("expert calibration requires Original PRO".into());
    }

    if !vendor_binder::set_display_feature(26, gamut, 0) {
        DISPLAY_APPLY_ACK.store(0, Ordering::Release);
        return Err("display HAL expert gamut transaction failed".into());
    }

    mutate_persisted_state(|s| s.expert_gamut = gamut).inspect_err(|_| {
        DISPLAY_APPLY_ACK.store(0, Ordering::Release);
    })?;
    DISPLAY_APPLY_ACK.store(1, Ordering::Release);
    Ok(())
}

pub(super) fn set_expert_channel(channel: i32, value: i32) -> Result<(), String> {
    service_control::remember("display.hal", serde_json::json!(true))?;
    let display_color = persisted_state()
        .lock()
        .ok()
        .map(|state| state.display_color)
        .unwrap_or(-1);

    if display_color != 0 {
        return Err("expert calibration requires Original PRO".into());
    }

    let Some((min, max)) = expert_value_range(channel) else {
        return Err("invalid expert channel".into());
    };

    if value < min || value > max {
        return Err(format!(
            "expert channel {channel} out of range {min}..{max}: {value}"
        ));
    }

    if !vendor_binder::set_display_feature(26, value, channel) {
        DISPLAY_APPLY_ACK.store(0, Ordering::Release);
        return Err(format!(
            "display HAL expert channel transaction failed channel={channel}"
        ));
    }

    mutate_persisted_state(|s| s.expert[(channel - 1) as usize] = value).inspect_err(|_| {
        DISPLAY_APPLY_ACK.store(0, Ordering::Release);
    })?;
    DISPLAY_APPLY_ACK.store(1, Ordering::Release);
    Ok(())
}

pub(super) fn reset_expert_display() -> Result<(), String> {
    const DEFAULTS: &[(i32, i32)] = &[
        (1, 255),
        (2, 255),
        (3, 255),
        (4, 0),
        (5, 0),
        (6, 0),
        (7, 50),
        (8, 262),
    ];

    set_display_color(0)?;
    set_display_temp(2)?;

    if !vendor_binder::set_display_feature(26, 1, 0) {
        return Err("display HAL reset gamut failed".into());
    }

    for &(channel, value) in DEFAULTS {
        if !vendor_binder::set_display_feature(26, value, channel) {
            return Err(format!("display HAL reset channel {channel} failed"));
        }
    }

    mutate_persisted_state(|s| {
        s.display_color = 0;
        s.display_temp = 2;
        s.expert_gamut = 1;
        s.expert = [255, 255, 255, 0, 0, 0, 50, 262];
    })
    .inspect_err(|_| {
        DISPLAY_APPLY_ACK.store(0, Ordering::Release);
    })?;
    DISPLAY_APPLY_ACK.store(1, Ordering::Release);

    Ok(())
}

fn run_settings_command(args: &[&str]) -> Result<String, String> {
    let mut command_args = Vec::with_capacity(args.len() + 1);
    command_args.push("settings");
    command_args.extend_from_slice(args);
    let output =
        run_process_with_timeout("/system/bin/cmd", &command_args, Duration::from_secs(3))?;

    if !output.status.success() {
        return Err(format!(
            "settings {:?} failed status={}",
            args, output.status
        ));
    }

    Ok(String::from_utf8_lossy(&output.stdout).trim().to_string())
}

pub(super) fn set_sunlight(enabled: bool) -> Result<(), String> {
    service_control::remember("display.hal", serde_json::json!(true))?;
    if enabled {
        let current = run_settings_command(&["get", "system", "screen_brightness"])?
            .parse::<i32>()
            .map_err(|_| "screen_brightness is not numeric".to_string())?;

        if !vendor_binder::set_display_feature(12, 1, 255) {
            DISPLAY_APPLY_ACK.store(0, Ordering::Release);
            return Err("display HAL sunlight enable failed".into());
        }

        let target = (current + 13).clamp(1, 255);

        if let Err(e) =
            run_settings_command(&["put", "system", "screen_brightness", &target.to_string()])
        {
            let _ = vendor_binder::set_display_feature(12, 0, 255);
            DISPLAY_APPLY_ACK.store(0, Ordering::Release);
            return Err(e);
        }

        mutate_persisted_state(|s| {
            s.sunlight = 1;
            s.brightness_prev = current;
        })
        .inspect_err(|_| {
            DISPLAY_APPLY_ACK.store(0, Ordering::Release);
        })?;
        DISPLAY_SUNLIGHT_STATE.store(1, Ordering::Release);
        DISPLAY_APPLY_ACK.store(1, Ordering::Release);

        Ok(())
    } else {
        if !vendor_binder::set_display_feature(12, 0, 255) {
            DISPLAY_APPLY_ACK.store(0, Ordering::Release);
            return Err("display HAL sunlight disable failed".into());
        }

        let previous = persisted_state()
            .lock()
            .ok()
            .map(|s| s.brightness_prev)
            .unwrap_or(-1);

        if previous >= 1 {
            run_settings_command(&["put", "system", "screen_brightness", &previous.to_string()])?;
        }

        mutate_persisted_state(|s| {
            s.sunlight = 0;
            s.brightness_prev = -1;
        })
        .inspect_err(|_| {
            DISPLAY_APPLY_ACK.store(0, Ordering::Release);
        })?;
        DISPLAY_SUNLIGHT_STATE.store(0, Ordering::Release);
        DISPLAY_APPLY_ACK.store(1, Ordering::Release);

        Ok(())
    }
}

fn parse_number_after(line: &str, key: &str) -> Option<f64> {
    let pos = line.find(key)?;
    let tail = &line[pos + key.len()..];

    let token: String = tail
        .chars()
        .skip_while(|c| c.is_whitespace() || *c == '=' || *c == ':')
        .take_while(|c| c.is_ascii_digit() || *c == '.')
        .collect();

    token.parse::<f64>().ok()
}

pub(super) fn scaled_display_density(native_density: i32, width: i32) -> i32 {
    (native_density * width + 610) / 1220
}

pub(super) fn refresh_display_info() {
    let mut width = -1;
    let mut height = -1;
    let mut density = -1;
    let mut native_density = -1;
    let mut current_x10 = -1;
    let mut max_x10 = -1;

    if let Ok(output) = run_process_with_timeout(
        "/system/bin/cmd",
        &["window", "size"],
        Duration::from_millis(1500),
    ) {
        let text = String::from_utf8_lossy(&output.stdout);
        let mut physical_size = None;
        let mut override_size = None;

        for line in text.lines() {
            let parsed = line
                .split_once(':')
                .and_then(|(_, raw)| raw.trim().split_once('x'))
                .and_then(|(w, h)| Some((w.trim().parse().ok()?, h.trim().parse().ok()?)));

            if line.contains("Override size:") {
                override_size = parsed;
            } else if line.contains("Physical size:") {
                physical_size = parsed;
            }
        }

        if let Some((parsed_width, parsed_height)) = override_size.or(physical_size) {
            width = parsed_width;
            height = parsed_height;
        }
    }

    if let Ok(output) = run_process_with_timeout(
        "/system/bin/cmd",
        &["window", "density"],
        Duration::from_millis(1500),
    ) {
        let text = String::from_utf8_lossy(&output.stdout);
        for line in text.lines() {
            if line.contains("Override density:") {
                density = line
                    .split(':')
                    .nth(1)
                    .and_then(|raw| raw.trim().parse::<i32>().ok())
                    .unwrap_or(-1);
            } else if line.contains("Physical density:") {
                native_density = line
                    .split(':')
                    .nth(1)
                    .and_then(|raw| raw.trim().parse::<i32>().ok())
                    .unwrap_or(-1);
            }
        }
    }

    if native_density <= 0
        && let Ok(output) = run_process_with_timeout(
            "/system/bin/getprop",
            &["ro.sf.lcd_density"],
            Duration::from_millis(1500),
        )
    {
        native_density = String::from_utf8_lossy(&output.stdout)
            .trim()
            .parse::<i32>()
            .unwrap_or(-1);
    }
    if density <= 0 {
        density = native_density;
    }

    for path in [
        "/sys/devices/virtual/mi_display/disp_feature/disp-DSI-0/dynamic_fps",
        "/sys/class/mi_display/disp-DSI-0/dynamic_fps",
    ] {
        if let Ok(raw) = fs::read_to_string(path)
            && let Ok(rate) = raw.trim().parse::<f64>()
            && (1.0..=1000.0).contains(&rate)
        {
            current_x10 = (rate * 10.0).round() as i32;
            break;
        }
    }

    if let Ok(output) = run_process_with_timeout(
        "/system/bin/dumpsys",
        &["display"],
        Duration::from_millis(1500),
    ) {
        let text = String::from_utf8_lossy(&output.stdout);
        let mut active_id: Option<i32> = None;

        for line in text.lines() {
            if active_id.is_none()
                && let Some(v) = parse_number_after(line, "mActiveModeId")
            {
                active_id = Some(v as i32);
            }

            for key in ["fps=", "refreshRate=", "refreshRate:"] {
                if let Some(v) = parse_number_after(line, key)
                    && (1.0..=1000.0).contains(&v)
                {
                    let x10 = (v * 10.0).round() as i32;

                    if x10 > max_x10 {
                        max_x10 = x10;
                    }

                    if let Some(id) = active_id {
                        let id_a = format!("id={id}");
                        let id_b = format!("modeId={id}");

                        if (line.contains(&id_a) || line.contains(&id_b)) && current_x10 <= 0 {
                            current_x10 = x10;
                        }
                    }
                }
            }
        }
    }

    // Prefer the ROM's configured peak over the panel capability. This keeps
    // the UI truthful when adaptive refresh is currently idling below the
    // user's selected 90/120 Hz setting.
    for (namespace, key) in [
        ("system", "peak_refresh_rate"),
        ("secure", "user_refresh_rate"),
        ("system", "user_refresh_rate"),
    ] {
        if let Ok(output) = run_process_with_timeout(
            "/system/bin/cmd",
            &["settings", "get", namespace, key],
            Duration::from_millis(1500),
        ) && let Ok(rate) = String::from_utf8_lossy(&output.stdout)
            .trim()
            .parse::<f64>()
            && (1.0..=1000.0).contains(&rate)
        {
            max_x10 = (rate * 10.0).round() as i32;
            break;
        }
    }

    DISPLAY_WIDTH.store(width, Ordering::Release);
    DISPLAY_HEIGHT.store(height, Ordering::Release);
    DISPLAY_DENSITY.store(density, Ordering::Release);
    DISPLAY_NATIVE_DENSITY.store(native_density, Ordering::Release);
    DISPLAY_HZ_X10.store(current_x10, Ordering::Release);
    DISPLAY_MAX_HZ_X10.store(max_x10, Ordering::Release);
}

pub(super) fn apply_display_resolution(
    width: i32,
    height: i32,
    density: i32,
    persist: bool,
) -> Result<(), String> {
    capture_window_originals()?;
    let native = width <= 0 || height <= 0 || (width == 1220 && height == 2712);
    let detected_density = DISPLAY_NATIVE_DENSITY.load(Ordering::Acquire);
    let native_density = if detected_density > 0 {
        detected_density
    } else {
        520
    };
    let target_density = if native {
        native_density
    } else if density > 0 {
        density
    } else {
        scaled_display_density(native_density, width)
    };

    let run_wm = |args: &[&str]| -> Result<(), String> {
        let mut command_args = Vec::with_capacity(args.len() + 1);
        command_args.push("window");
        command_args.extend_from_slice(args);
        let output =
            run_process_with_timeout("/system/bin/cmd", &command_args, Duration::from_secs(3))
                .map_err(|error| format!("wm {}: {error}", args.join(" ")))?;
        if output.status.success() {
            Ok(())
        } else {
            Err(format!(
                "wm {} failed: {}",
                args.join(" "),
                String::from_utf8_lossy(&output.stderr).trim()
            ))
        }
    };

    if native {
        run_wm(&["size", "reset"])?;
        run_wm(&["density", "reset"])?;
    } else {
        let size = format!("{width}x{height}");
        let density = target_density.to_string();
        run_wm(&["size", &size])?;
        run_wm(&["density", &density])?;
    }

    let expected_width = if native { 1220 } else { width };
    let expected_height = if native { 2712 } else { height };
    let mut verified = false;
    for _ in 0..4 {
        std::thread::sleep(Duration::from_millis(35));
        refresh_display_info();
        verified = DISPLAY_WIDTH.load(Ordering::Acquire) == expected_width
            && DISPLAY_HEIGHT.load(Ordering::Acquire) == expected_height
            && DISPLAY_DENSITY.load(Ordering::Acquire) == target_density;
        if verified {
            break;
        }
    }
    if !verified {
        return Err(format!(
            "display resolution verify failed: requested {expected_width}x{expected_height} {target_density}dpi, live {}x{} {}dpi",
            DISPLAY_WIDTH.load(Ordering::Acquire),
            DISPLAY_HEIGHT.load(Ordering::Acquire),
            DISPLAY_DENSITY.load(Ordering::Acquire),
        ));
    }

    if persist {
        mutate_persisted_state(|state| {
            if native {
                state.display_width = 0;
                state.display_height = 0;
                state.display_density = 0;
            } else {
                state.display_width = width;
                state.display_height = height;
                state.display_density = target_density;
            }
        })
        .inspect_err(|_| {
            DISPLAY_APPLY_ACK.store(0, Ordering::Release);
        })?;
    }

    DISPLAY_APPLY_ACK.store(1, Ordering::Release);
    Ok(())
}

pub(super) fn screen_is_on() -> Option<bool> {
    for path in [
        "/sys/class/backlight/panel0-backlight/actual_brightness",
        "/sys/class/backlight/panel0-backlight/brightness",
        "/sys/class/leds/lcd-backlight/brightness",
    ] {
        if let Ok(raw) = fs::read_to_string(path)
            && let Ok(value) = raw.trim().parse::<i64>()
        {
            return Some(value > 0);
        }
    }

    let output = run_process_with_timeout(
        "/system/bin/dumpsys",
        &["power"],
        Duration::from_millis(1500),
    )
    .ok()?;

    if !output.status.success() {
        return None;
    }

    let text = String::from_utf8_lossy(&output.stdout);

    if text.contains("mWakefulness=Awake") || text.contains("Display Power: state=ON") {
        Some(true)
    } else if text.contains("mWakefulness=Asleep")
        || text.contains("mWakefulness=Dozing")
        || text.contains("Display Power: state=OFF")
    {
        Some(false)
    } else {
        None
    }
}

pub(super) fn restore_sunlight(state: &PersistedState) {
    if state.sunlight == 1 {
        if vendor_binder::set_display_feature(12, 1, 255) {
            DISPLAY_SUNLIGHT_STATE.store(1, Ordering::Release);

            // A saved pre-reboot brightness must not be restored later as if
            // it belonged to the new boot/session. Keep the HAL state only.
            let _ = mutate_persisted_state(|s| s.brightness_prev = -1);
        }
    } else if state.sunlight == 0 && vendor_binder::set_display_feature(12, 0, 255) {
        DISPLAY_SUNLIGHT_STATE.store(0, Ordering::Release);
        let _ = mutate_persisted_state(|s| s.brightness_prev = -1);
    }
}

pub(super) fn window_override(kind: &str) -> Result<String, String> {
    let output =
        run_process_with_timeout("/system/bin/cmd", &["window", kind], Duration::from_secs(3))?;
    if !output.status.success() {
        return Err(format!("cannot capture original display {kind}"));
    }
    let text = String::from_utf8_lossy(&output.stdout);
    Ok(text
        .lines()
        .find_map(|line| {
            line.trim()
                .strip_prefix("Override ")
                .and_then(|line| line.split_once(':'))
                .map(|(_, value)| value.trim().to_string())
        })
        .unwrap_or_else(|| "reset".into()))
}

fn capture_window_originals() -> Result<(), String> {
    if service_control::original("window.original").is_some() {
        return Ok(());
    }
    service_control::remember(
        "window.original",
        serde_json::json!({"size": window_override("size")?, "density": window_override("density")?}),
    )
}
