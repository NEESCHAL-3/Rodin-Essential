//! Parse and dispatch the daemon wire commands under the service gate.

use crate::charging::{apply_charging_profile, configure_bypass};
use crate::cpu::{
    reset_cpu_cluster_freq_range, set_cpu_cluster_freq_range, set_cpu_cluster_max_freq,
    set_cpu_cluster_min_freq, set_cpu_core, set_cpu_governor, set_cpu_manual,
};
use crate::display::{
    DISPLAY_DOLBY_STATE, DISPLAY_SILKY_STATE, DISPLAY_VIDEO_STATE, apply_display_resolution,
    reset_expert_display, set_display_color, set_display_temp, set_display_toggle,
    set_expert_channel, set_expert_gamut, set_sunlight,
};
use crate::gpu::{
    set_gpu_ged_boost, set_gpu_governor, set_gpu_max_freq, set_gpu_min_freq, set_gpu_power_policy,
    set_gpu_uncap,
};
use crate::memory::{
    compact_zram, set_io_scheduler, set_zram_algorithm, set_zram_size, set_zram_swappiness,
    tuning_capabilities_json,
};
use crate::persistence::{persisted_state, record_successful_command};
use crate::profile::apply_performance_profile;
use crate::service_lifecycle::{ServiceTransition, transition_service};
use crate::telemetry::snapshot;
use crate::touch::set_touch_profile;
use crate::{
    PROTOCOL_VERSION, app_runtime, game_monitor, service_control, subsystem_clocks, system_colors,
};

pub fn handle_command(line: &str) -> String {
    let cmd = line.trim();
    if cmd == "GET game.focus" {
        return match app_runtime::foreground() {
            Ok(app) => format!("OK {}", app.map_or_else(|| "-".into(), |a| a.package)),
            Err(e) => format!("ERR {e}"),
        };
    }
    if let Some(package) = cmd.strip_prefix("GET game.monitor ") {
        return game_monitor::sample(package);
    }
    if subsystem_clocks::is_command(cmd) {
        let _gate = match service_control::GATE.write() {
            Ok(gate) => gate,
            Err(_) => return "ERR service transition lock poisoned".into(),
        };
        return match subsystem_clocks::command(cmd) {
            Ok(value) => format!("OK {value}"),
            Err(error) => format!("ERR {error}"),
        };
    }
    if app_runtime::is_command(cmd) {
        if cmd.starts_with("GET ") {
            return match app_runtime::command(cmd) {
                Ok(value) => format!("OK {value}"),
                Err(error) => format!("ERR {error}"),
            };
        }
        let _gate = match service_control::GATE.write() {
            Ok(gate) => gate,
            Err(_) => return "ERR service transition lock poisoned".into(),
        };
        return match app_runtime::command(cmd) {
            Ok(value) => format!("OK {value}"),
            Err(error) => format!("ERR {error}"),
        };
    }
    if let Some(transition) = ServiceTransition::from_command(cmd) {
        let _gate = match service_control::GATE.write() {
            Ok(gate) => gate,
            Err(_) => return "ERR service transition lock poisoned".into(),
        };
        let result = transition_service(transition);
        return match result {
            Ok(()) => "OK applied".into(),
            Err(error) => format!("ERR {error}"),
        };
    }
    let _gate = match service_control::GATE.read() {
        Ok(gate) => gate,
        Err(_) => return "ERR service transition lock poisoned".into(),
    };
    if cmd.starts_with("SET ") || cmd.starts_with("ACTION ") {
        if let Err(error) = app_runtime::check_global_command(cmd) {
            return format!("ERR {error}");
        }
        if !service_control::enabled() {
            return "ERR Rodin Essential is disabled; enable it in Settings".into();
        }
        if let Err(error) = capture_feature_original(cmd) {
            return format!("ERR {error}");
        }
        if !service_control::configured() {
            if let Err(error) = service_control::set_intent(true, true) {
                return format!("ERR {error}");
            }
        }
    }
    handle_enabled_command(line)
}

fn handle_enabled_command(line: &str) -> String {
    let cmd = line.trim();
    if cmd == "PING" {
        return format!("OK PONG {PROTOCOL_VERSION}");
    }
    if cmd == "GET tuning.capabilities" {
        return format!("OK {}", tuning_capabilities_json());
    }

    if cmd == "GET snapshot" {
        return format!("OK {}", snapshot());
    }
    // SettingsProvider owns palette persistence. These commands deliberately
    // bypass hardware state recording and all background reassertion guards.
    if cmd == "GET system.colors" {
        return match system_colors::read() {
            Ok(state) => format!("OK {state}"),
            Err(error) => format!("ERR {error}"),
        };
    }
    if cmd == "SET system.colors.wallpaper" {
        return match system_colors::apply_wallpaper() {
            Ok(state) => format!("OK {state}"),
            Err(error) => format!("ERR {error}"),
        };
    }
    if cmd == "GET system.colors.contrast" {
        return match system_colors::read_contrast() {
            Ok(state) => format!("OK {state}"),
            Err(error) => format!("ERR {error}"),
        };
    }
    if let Some(args) = cmd.strip_prefix("SET system.colors.contrast ") {
        return match system_colors::apply_contrast(args) {
            Ok(state) => format!("OK {state}"),
            Err(error) => format!("ERR {error}"),
        };
    }
    if let Some(args) = cmd.strip_prefix("SET system.colors ") {
        return match system_colors::apply_custom(args) {
            Ok(state) => format!("OK {state}"),
            Err(error) => format!("ERR {error}"),
        };
    }

    let result: Result<(), String> = if let Some(arg) = cmd.strip_prefix("SET charging ") {
        let value = match arg.trim() {
            "standard" | "adaptive" => 0,
            "boost" => 90,
            raw => match raw.parse::<i32>() {
                Ok(value) => value,
                Err(_) => return "ERR invalid charging profile".into(),
            },
        };
        let bypass_enabled = persisted_state()
            .lock()
            .ok()
            .is_some_and(|state| state.bypass_charging == 1);
        if bypass_enabled {
            Err("disable bypass charging before changing the charging profile".into())
        } else {
            apply_charging_profile(value)
        }
    } else if let Some(arg) = cmd.strip_prefix("SET charging.bypass_threshold ") {
        arg.trim()
            .parse::<i32>()
            .map_err(|_| "invalid bypass threshold".to_string())
            .and_then(|threshold| configure_bypass(None, Some(threshold)))
    } else if let Some(arg) = cmd.strip_prefix("SET charging.bypass ") {
        match arg.trim() {
            "1" => configure_bypass(Some(true), None),
            "0" => configure_bypass(Some(false), None),
            _ => Err("invalid bypass charging state".into()),
        }
    } else if let Some(arg) = cmd.strip_prefix("SET touch ") {
        arg.trim()
            .parse::<i32>()
            .map_err(|_| "invalid touch profile".to_string())
            .and_then(set_touch_profile)
    } else if let Some(arg) = cmd.strip_prefix("SET display.expert.gamut ") {
        arg.trim()
            .parse::<i32>()
            .map_err(|_| "bad expert gamut".to_string())
            .and_then(set_expert_gamut)
    } else if let Some(rest) = cmd.strip_prefix("SET display.expert.channel ") {
        let mut parts = rest.split_whitespace();
        let channel = parts
            .next()
            .and_then(|v| v.parse::<i32>().ok())
            .unwrap_or(-1);
        let value = parts
            .next()
            .and_then(|v| v.parse::<i32>().ok())
            .unwrap_or(i32::MIN);
        set_expert_channel(channel, value)
    } else if cmd == "SET display.expert.reset" {
        reset_expert_display()
    } else if let Some(arg) = cmd.strip_prefix("SET display.color ") {
        arg.trim()
            .parse::<i32>()
            .map_err(|_| "bad display color".to_string())
            .and_then(set_display_color)
    } else if let Some(arg) = cmd.strip_prefix("SET display.temp ") {
        arg.trim()
            .parse::<i32>()
            .map_err(|_| "bad display temp".to_string())
            .and_then(set_display_temp)
    } else if let Some(arg) = cmd.strip_prefix("SET display.sunlight ") {
        match arg.trim() {
            "1" => set_sunlight(true),
            "0" => set_sunlight(false),
            _ => Err("invalid sunlight state".into()),
        }
    } else if let Some(arg) = cmd.strip_prefix("SET display.silky ") {
        match arg.trim() {
            "1" => set_display_toggle(57, true, &DISPLAY_SILKY_STATE),
            "0" => set_display_toggle(57, false, &DISPLAY_SILKY_STATE),
            _ => Err("invalid silky state".into()),
        }
    } else if let Some(arg) = cmd.strip_prefix("SET display.video ") {
        match arg.trim() {
            "1" => set_display_toggle(27, true, &DISPLAY_VIDEO_STATE),
            "0" => set_display_toggle(27, false, &DISPLAY_VIDEO_STATE),
            _ => Err("invalid video state".into()),
        }
    } else if let Some(arg) = cmd.strip_prefix("SET display.dolby ") {
        match arg.trim() {
            "1" => set_display_toggle(44, true, &DISPLAY_DOLBY_STATE),
            "0" => set_display_toggle(44, false, &DISPLAY_DOLBY_STATE),
            _ => Err("invalid dolby state".into()),
        }
    } else if let Some(arg) = cmd.strip_prefix("SET perf ") {
        arg.trim()
            .parse::<i32>()
            .map_err(|_| "bad profile".to_string())
            .and_then(apply_performance_profile)
    } else if let Some(arg) = cmd.strip_prefix("SET cpu.manual ") {
        match arg.trim() {
            "1" => set_cpu_manual(true),
            "0" => set_cpu_manual(false),
            _ => Err("invalid CPU manual state".into()),
        }
    } else if let Some(rest) = cmd.strip_prefix("SET cpu.core ") {
        let mut parts = rest.split_whitespace();
        let cpu = parts
            .next()
            .and_then(|value| value.parse::<usize>().ok())
            .unwrap_or(usize::MAX);
        let online = parts.next().unwrap_or("");

        if parts.next().is_some() {
            Err("too many CPU core arguments".into())
        } else {
            match online {
                "1" => set_cpu_core(cpu, true),
                "0" => set_cpu_core(cpu, false),
                _ => Err("invalid CPU core state".into()),
            }
        }
    } else if let Some(rest) = cmd.strip_prefix("SET cpu.gov ") {
        let mut parts = rest.split_whitespace();
        let policy = parts
            .next()
            .and_then(|v| v.parse::<i32>().ok())
            .unwrap_or(-1);
        let governor = parts.next().unwrap_or("");
        set_cpu_governor(policy, governor)
    } else if let Some(rest) = cmd.strip_prefix("SET cpu.min_freq ") {
        let mut parts = rest.split_whitespace();
        let policy = parts
            .next()
            .and_then(|v| v.parse::<i32>().ok())
            .unwrap_or(-1);
        let mhz = parts
            .next()
            .and_then(|v| v.parse::<i32>().ok())
            .unwrap_or(0);
        set_cpu_cluster_min_freq(policy, mhz)
    } else if let Some(rest) = cmd.strip_prefix("SET cpu.max_freq ") {
        let mut parts = rest.split_whitespace();
        let policy = parts
            .next()
            .and_then(|v| v.parse::<i32>().ok())
            .unwrap_or(-1);
        let mhz = parts
            .next()
            .and_then(|v| v.parse::<i32>().ok())
            .unwrap_or(0);
        set_cpu_cluster_max_freq(policy, mhz)
    } else if let Some(rest) = cmd.strip_prefix("SET cpu.freq_range ") {
        let mut parts = rest.split_whitespace();
        let policy = parts
            .next()
            .and_then(|v| v.parse::<i32>().ok())
            .unwrap_or(-1);
        let min_mhz = parts
            .next()
            .and_then(|v| v.parse::<i32>().ok())
            .unwrap_or(0);
        let max_mhz = parts
            .next()
            .and_then(|v| v.parse::<i32>().ok())
            .unwrap_or(0);
        set_cpu_cluster_freq_range(policy, min_mhz, max_mhz)
    } else if let Some(arg) = cmd.strip_prefix("SET cpu.freq_reset ") {
        let policy = arg.trim().parse::<i32>().unwrap_or(-1);
        reset_cpu_cluster_freq_range(policy)
    } else if let Some(arg) = cmd.strip_prefix("SET gpu.gov ") {
        set_gpu_governor(arg.trim())
    } else if let Some(arg) = cmd.strip_prefix("SET io.scheduler ") {
        set_io_scheduler(arg.trim())
    } else if let Some(rest) = cmd.strip_prefix("SET display.res ") {
        let mut parts = rest.split_whitespace();
        let width = parts
            .next()
            .and_then(|v| v.parse::<i32>().ok())
            .unwrap_or(0);
        let height = parts
            .next()
            .and_then(|v| v.parse::<i32>().ok())
            .unwrap_or(0);
        let density = parts
            .next()
            .and_then(|v| v.parse::<i32>().ok())
            .unwrap_or(0);

        apply_display_resolution(width, height, density, true)
    } else if let Some(arg) = cmd.strip_prefix("SET zram.size ") {
        arg.trim()
            .parse::<i32>()
            .map_err(|_| "bad zram size".to_string())
            .and_then(set_zram_size)
    } else if let Some(arg) = cmd.strip_prefix("SET zram.algorithm ") {
        set_zram_algorithm(arg.trim())
    } else if let Some(arg) = cmd.strip_prefix("SET zram.swappiness ") {
        arg.trim()
            .parse::<i32>()
            .map_err(|_| "bad swappiness".to_string())
            .and_then(set_zram_swappiness)
    } else if cmd == "ACTION zram.compact" {
        compact_zram()
    } else if let Some(arg) = cmd.strip_prefix("SET gpu.min_freq ") {
        arg.trim()
            .parse::<i32>()
            .map_err(|_| "bad gpu min freq".to_string())
            .and_then(set_gpu_min_freq)
    } else if let Some(arg) = cmd.strip_prefix("SET gpu.max_freq ") {
        arg.trim()
            .parse::<i32>()
            .map_err(|_| "bad gpu max freq".to_string())
            .and_then(set_gpu_max_freq)
    } else if let Some(arg) = cmd.strip_prefix("SET gpu.governor ") {
        set_gpu_governor(arg.trim())
    } else if let Some(arg) = cmd.strip_prefix("SET gpu.ged_boost ") {
        arg.trim()
            .parse::<i32>()
            .map_err(|_| "bad ged boost flag".to_string())
            .and_then(|v| set_gpu_ged_boost(v == 1))
    } else if let Some(arg) = cmd.strip_prefix("SET gpu.power_policy ") {
        set_gpu_power_policy(arg.trim())
    } else if let Some(arg) = cmd.strip_prefix("SET gpu.uncap ") {
        arg.trim()
            .parse::<i32>()
            .map_err(|_| "bad uncap flag".to_string())
            .and_then(|v| set_gpu_uncap(v == 1))
    } else if cmd == "ACTION gpu.uncap_full_speed" {
        set_gpu_uncap(true)
    } else {
        return "ERR unknown command".into();
    };

    match result {
        Ok(()) => match record_successful_command(cmd) {
            Ok(()) => "OK applied".into(),
            Err(error) => format!("ERR applied but persistence failed: {error}"),
        },
        Err(e) => format!("ERR {e}"),
    }
}

fn capture_feature_original(cmd: &str) -> Result<(), String> {
    if cmd.starts_with("SET system.colors") {
        system_colors::capture_original()?;
    }
    Ok(())
}
