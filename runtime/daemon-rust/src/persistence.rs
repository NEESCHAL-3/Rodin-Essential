use crate::charging::{normalize_charging_profile, parse_charging_profile, valid_charging_profile};
use crate::cpu::valid_mi_thermal_config_mode;
use crate::{app_runtime, bypass_policy};
use std::fs;
use std::fs::OpenOptions;
use std::io::Write;
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::sync::atomic::AtomicI32;
use std::sync::{Mutex, OnceLock};

const DEFAULT_STATE_DIR: &str = "/data/adb/rodin-essential";
const STATE_DIR_ENV: &str = "RODIN_STATE_DIR";

pub(super) static PERSISTENCE_LOADED: AtomicI32 = AtomicI32::new(0);

#[derive(Clone, serde::Serialize, serde::Deserialize)]
#[serde(default)]
pub(super) struct PersistedState {
    pub(super) charging: i32,
    pub(super) bypass_charging: i32,
    pub(super) bypass_threshold: i32,
    pub(super) touch: i32,
    pub(super) display_color: i32,
    pub(super) display_temp: i32,
    pub(super) display_width: i32,
    pub(super) display_height: i32,
    pub(super) display_density: i32,
    pub(super) sunlight: i32,
    pub(super) silky: i32,
    pub(super) video: i32,
    pub(super) dolby: i32,
    pub(super) expert_gamut: i32,
    pub(super) expert: [i32; 8],
    pub(super) perf: i32,
    pub(super) gpu_profile_cpu_isolated: i32,
    pub(super) cpu_manual: i32,
    pub(super) cpu_online_mask: i32,
    pub(super) cpu0: String,
    pub(super) cpu4: String,
    pub(super) cpu7: String,
    pub(super) gpu: String,
    pub(super) io: String,
    pub(super) brightness_prev: i32,
    pub(super) zram_size_mb: i32,
    pub(super) zram_algorithm: String,
    pub(super) zram_swappiness: i32,
    pub(super) gpu_min_freq_mhz: i32,
    pub(super) gpu_max_freq_mhz: i32,
    pub(super) gpu_governor: String,
    pub(super) gpu_ged_boost: i32,
    pub(super) gpu_uncap: i32,
    pub(super) gpu_power_policy: String,
    pub(super) cpu_min_freq0: i32,
    pub(super) cpu_max_freq0: i32,
    pub(super) cpu_min_freq4: i32,
    pub(super) cpu_max_freq4: i32,
    pub(super) cpu_min_freq7: i32,
    pub(super) cpu_max_freq7: i32,
    pub(super) cpu_thermal_mode_prev: i32,
}

impl Default for PersistedState {
    fn default() -> Self {
        Self {
            charging: 0,
            bypass_charging: 0,
            bypass_threshold: 0,
            touch: -1,
            display_color: -1,
            display_temp: -1,
            display_width: -1,
            display_height: -1,
            display_density: -1,
            sunlight: -1,
            silky: -1,
            video: -1,
            dolby: -1,
            expert_gamut: 1,
            expert: [128, 128, 128, 128, 0, 0, 50, 255],
            perf: 0,
            gpu_profile_cpu_isolated: 1,
            cpu_manual: 0,
            cpu_online_mask: 0xFF,
            cpu0: String::new(),
            cpu4: String::new(),
            cpu7: String::new(),
            gpu: String::new(),
            io: String::new(),
            brightness_prev: -1,
            zram_size_mb: 8192,
            zram_algorithm: "lz4".to_string(),
            zram_swappiness: 100,
            gpu_min_freq_mhz: 260,
            gpu_max_freq_mhz: 1300,
            gpu_governor: "simple_ondemand".to_string(),
            gpu_ged_boost: 0,
            gpu_uncap: 0,
            gpu_power_policy: "coarse_demand".to_string(),
            cpu_min_freq0: -1,
            cpu_max_freq0: -1,
            cpu_min_freq4: -1,
            cpu_max_freq4: -1,
            cpu_min_freq7: -1,
            cpu_max_freq7: -1,
            cpu_thermal_mode_prev: -1,
        }
    }
}

static PERSISTED_STATE: OnceLock<Mutex<PersistedState>> = OnceLock::new();
static RESOLVED_STATE_DIR: OnceLock<PathBuf> = OnceLock::new();

pub(super) fn state_dir() -> &'static Path {
    RESOLVED_STATE_DIR
        .get_or_init(|| {
            std::env::var_os(STATE_DIR_ENV)
                .filter(|value| !value.is_empty())
                .map(PathBuf::from)
                .filter(|path| path.is_absolute())
                .unwrap_or_else(|| PathBuf::from(DEFAULT_STATE_DIR))
        })
        .as_path()
}

pub(super) fn state_file() -> PathBuf {
    state_dir().join("state.conf")
}

fn load_persisted_state() -> PersistedState {
    let Ok(raw) = fs::read_to_string(state_file()) else {
        return cleared_device_state();
    };
    parse_persisted_state(&raw)
}

pub(super) fn parse_persisted_state(raw: &str) -> PersistedState {
    // State written before GPU/CPU profile isolation did not carry this key.
    // Mark an existing file as legacy until the parser finds the new marker.
    let mut state = PersistedState {
        gpu_profile_cpu_isolated: 0,
        ..PersistedState::default()
    };

    for line in raw.lines() {
        let line = line.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }

        let Some((key, value)) = line.split_once('=') else {
            continue;
        };

        let key = key.trim();
        let value = value.trim();
        let int_value = || value.parse::<i32>().ok();

        match key {
            "charging" => {
                if let Some(v) = int_value() {
                    state.charging = v;
                }
            }
            "bypass_charging" => {
                if let Some(v) = int_value() {
                    state.bypass_charging = if v == 1 { 1 } else { 0 };
                }
            }
            "bypass_threshold" => {
                if let Some(v) = int_value().filter(|v| bypass_policy::valid_threshold(*v)) {
                    state.bypass_threshold = v;
                }
            }
            "touch" => {
                if let Some(v) = int_value() {
                    state.touch = v;
                }
            }
            "display_color" => {
                if let Some(v) = int_value() {
                    state.display_color = v;
                }
            }
            "display_temp" => {
                if let Some(v) = int_value() {
                    state.display_temp = v;
                }
            }
            "display_width" => {
                if let Some(v) = int_value() {
                    state.display_width = v;
                }
            }
            "display_height" => {
                if let Some(v) = int_value() {
                    state.display_height = v;
                }
            }
            "display_density" => {
                if let Some(v) = int_value() {
                    state.display_density = v;
                }
            }
            "sunlight" => {
                if let Some(v) = int_value() {
                    state.sunlight = v;
                }
            }
            "silky" => {
                if let Some(v) = int_value() {
                    state.silky = v;
                }
            }
            "video" => {
                if let Some(v) = int_value() {
                    state.video = v;
                }
            }
            "dolby" => {
                if let Some(v) = int_value() {
                    state.dolby = v;
                }
            }
            "expert_gamut" => {
                if let Some(v) = int_value() {
                    state.expert_gamut = v;
                }
            }
            "expert_1" => {
                if let Some(v) = int_value() {
                    state.expert[0] = v;
                }
            }
            "expert_2" => {
                if let Some(v) = int_value() {
                    state.expert[1] = v;
                }
            }
            "expert_3" => {
                if let Some(v) = int_value() {
                    state.expert[2] = v;
                }
            }
            "expert_4" => {
                if let Some(v) = int_value() {
                    state.expert[3] = v;
                }
            }
            "expert_5" => {
                if let Some(v) = int_value() {
                    state.expert[4] = v;
                }
            }
            "expert_6" => {
                if let Some(v) = int_value() {
                    state.expert[5] = v;
                }
            }
            "expert_7" => {
                if let Some(v) = int_value() {
                    state.expert[6] = v;
                }
            }
            "expert_8" => {
                if let Some(v) = int_value() {
                    state.expert[7] = v;
                }
            }
            "perf" => {
                if let Some(v) = int_value() {
                    state.perf = v;
                }
            }
            "gpu_profile_cpu_isolated" => {
                if let Some(v) = int_value() {
                    state.gpu_profile_cpu_isolated = if v == 1 { 1 } else { 0 };
                }
            }
            "cpu_manual" => {
                if let Some(v) = int_value() {
                    state.cpu_manual = if v == -1 {
                        -1
                    } else if v == 1 {
                        1
                    } else {
                        0
                    };
                }
            }
            "cpu_online_mask" => {
                if let Some(v) = int_value() {
                    state.cpu_online_mask = (v | 0x01) & 0xFF;
                }
            }
            "cpu0" => state.cpu0 = value.to_string(),
            "cpu4" => state.cpu4 = value.to_string(),
            "cpu7" => state.cpu7 = value.to_string(),
            "gpu" => state.gpu = value.to_string(),
            "io" => state.io = value.to_string(),
            "brightness_prev" => {
                if let Some(v) = int_value() {
                    state.brightness_prev = v;
                }
            }
            "zram_size_mb" => {
                if let Some(v) = int_value() {
                    state.zram_size_mb = v;
                }
            }
            "zram_algorithm" => state.zram_algorithm = value.to_string(),
            "zram_swappiness" => {
                if let Some(v) = int_value() {
                    state.zram_swappiness = v;
                }
            }
            "gpu_min_freq_mhz" => {
                if let Some(v) = int_value() {
                    state.gpu_min_freq_mhz = v;
                }
            }
            "gpu_max_freq_mhz" => {
                if let Some(v) = int_value() {
                    state.gpu_max_freq_mhz = v;
                }
            }
            "gpu_governor" => state.gpu_governor = value.to_string(),
            "gpu_ged_boost" => {
                if let Some(v) = int_value() {
                    state.gpu_ged_boost = v;
                }
            }
            "gpu_uncap" => {
                if let Some(v) = int_value() {
                    state.gpu_uncap = v;
                }
            }
            "gpu_power_policy" => state.gpu_power_policy = value.to_string(),
            "cpu_min_freq0" => {
                if let Some(v) = int_value() {
                    state.cpu_min_freq0 = v;
                }
            }
            "cpu_max_freq0" => {
                if let Some(v) = int_value() {
                    state.cpu_max_freq0 = v;
                }
            }
            "cpu_min_freq4" => {
                if let Some(v) = int_value() {
                    state.cpu_min_freq4 = v;
                }
            }
            "cpu_max_freq4" => {
                if let Some(v) = int_value() {
                    state.cpu_max_freq4 = v;
                }
            }
            "cpu_min_freq7" => {
                if let Some(v) = int_value() {
                    state.cpu_min_freq7 = v;
                }
            }
            "cpu_max_freq7" => {
                if let Some(v) = int_value() {
                    state.cpu_max_freq7 = v;
                }
            }
            "cpu_thermal_mode_prev" => {
                if let Some(v) = int_value() {
                    state.cpu_thermal_mode_prev = if valid_mi_thermal_config_mode(v) {
                        v
                    } else {
                        -1
                    };
                }
            }
            _ => {}
        }
    }

    if state.charging != -1 {
        state.charging = normalize_charging_profile(state.charging);
    }
    if !(1..=3).contains(&state.touch) {
        state.touch = -1;
    }
    if !(-1..=2).contains(&state.display_color) {
        state.display_color = -1;
    }
    if !matches!(state.display_temp, -1 | 1..=3) {
        state.display_temp = -1;
    }
    if !matches!(state.sunlight, -1..=1) {
        state.sunlight = -1;
    }
    if !matches!(state.silky, -1..=1) {
        state.silky = -1;
    }
    if !matches!(state.video, -1..=1) {
        state.video = -1;
    }
    if !matches!(state.dolby, -1..=1) {
        state.dolby = -1;
    }

    state
}

pub(super) fn persisted_state() -> &'static Mutex<PersistedState> {
    PERSISTED_STATE.get_or_init(|| Mutex::new(load_persisted_state()))
}

pub(super) fn save_persisted_state(state: &PersistedState) -> Result<(), String> {
    // Maintenance guards consume effective targets. Only the user's global
    // preferences may reach state.conf while an app temporarily owns controls.
    let global = app_runtime::global_preferences(state)?;
    let state = &global;
    let state_dir = state_dir();
    fs::create_dir_all(state_dir).map_err(|e| format!("state mkdir: {e}"))?;
    fs::set_permissions(state_dir, fs::Permissions::from_mode(0o700))
        .map_err(|e| format!("state directory permissions: {e}"))?;

    let mut out = String::new();
    out.push_str(&format!("charging={}\n", state.charging));
    out.push_str(&format!("bypass_charging={}\n", state.bypass_charging));
    out.push_str(&format!("bypass_threshold={}\n", state.bypass_threshold));
    out.push_str(&format!("touch={}\n", state.touch));
    out.push_str(&format!("display_color={}\n", state.display_color));
    out.push_str(&format!("display_temp={}\n", state.display_temp));
    out.push_str(&format!("display_width={}\n", state.display_width));
    out.push_str(&format!("display_height={}\n", state.display_height));
    out.push_str(&format!("display_density={}\n", state.display_density));
    out.push_str(&format!("sunlight={}\n", state.sunlight));
    out.push_str(&format!("silky={}\n", state.silky));
    out.push_str(&format!("video={}\n", state.video));
    out.push_str(&format!("dolby={}\n", state.dolby));
    out.push_str(&format!("expert_gamut={}\n", state.expert_gamut));

    for (index, value) in state.expert.iter().enumerate() {
        out.push_str(&format!("expert_{}={}\n", index + 1, value));
    }

    out.push_str(&format!("perf={}\n", state.perf));
    out.push_str(&format!(
        "gpu_profile_cpu_isolated={}\n",
        state.gpu_profile_cpu_isolated
    ));
    out.push_str(&format!("cpu_manual={}\n", state.cpu_manual));
    out.push_str(&format!(
        "cpu_online_mask={}\n",
        state.cpu_online_mask | 0x01
    ));
    out.push_str(&format!("cpu0={}\n", state.cpu0));
    out.push_str(&format!("cpu4={}\n", state.cpu4));
    out.push_str(&format!("cpu7={}\n", state.cpu7));
    out.push_str(&format!("gpu={}\n", state.gpu));
    out.push_str(&format!("io={}\n", state.io));
    out.push_str(&format!("brightness_prev={}\n", state.brightness_prev));
    out.push_str(&format!("zram_size_mb={}\n", state.zram_size_mb));
    out.push_str(&format!("zram_algorithm={}\n", state.zram_algorithm));
    out.push_str(&format!("zram_swappiness={}\n", state.zram_swappiness));
    out.push_str(&format!("gpu_min_freq_mhz={}\n", state.gpu_min_freq_mhz));
    out.push_str(&format!("gpu_max_freq_mhz={}\n", state.gpu_max_freq_mhz));
    out.push_str(&format!("gpu_governor={}\n", state.gpu_governor));
    out.push_str(&format!("gpu_ged_boost={}\n", state.gpu_ged_boost));
    out.push_str(&format!("gpu_uncap={}\n", state.gpu_uncap));
    out.push_str(&format!("gpu_power_policy={}\n", state.gpu_power_policy));
    out.push_str(&format!("cpu_min_freq0={}\n", state.cpu_min_freq0));
    out.push_str(&format!("cpu_max_freq0={}\n", state.cpu_max_freq0));
    out.push_str(&format!("cpu_min_freq4={}\n", state.cpu_min_freq4));
    out.push_str(&format!("cpu_max_freq4={}\n", state.cpu_max_freq4));
    out.push_str(&format!("cpu_min_freq7={}\n", state.cpu_min_freq7));
    out.push_str(&format!("cpu_max_freq7={}\n", state.cpu_max_freq7));
    out.push_str(&format!(
        "cpu_thermal_mode_prev={}\n",
        state.cpu_thermal_mode_prev
    ));

    let state_file = state_file();
    let tmp = state_dir.join("state.conf.tmp");
    let mut file = OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .mode(0o600)
        .open(&tmp)
        .map_err(|e| format!("state open: {e}"))?;
    file.set_permissions(fs::Permissions::from_mode(0o600))
        .map_err(|e| format!("state temporary-file permissions: {e}"))?;
    file.write_all(out.as_bytes())
        .map_err(|e| format!("state write: {e}"))?;
    file.sync_all()
        .map_err(|e| format!("state file sync: {e}"))?;
    drop(file);
    fs::rename(&tmp, &state_file).map_err(|e| format!("state rename: {e}"))?;
    fs::set_permissions(&state_file, fs::Permissions::from_mode(0o600))
        .map_err(|e| format!("state file permissions: {e}"))?;
    fs::File::open(state_dir)
        .and_then(|dir| dir.sync_all())
        .map_err(|e| format!("state directory sync: {e}"))?;
    Ok(())
}

pub(super) fn mutate_persisted_state<F>(f: F) -> Result<(), String>
where
    F: FnOnce(&mut PersistedState),
{
    let mut guard = persisted_state()
        .lock()
        .map_err(|_| "persisted state lock poisoned".to_string())?;
    let mut candidate = guard.clone();
    f(&mut candidate);
    if !app_runtime::transient_write() {
        save_persisted_state(&candidate)?;
    }
    *guard = candidate;
    Ok(())
}

pub(super) fn record_successful_command(cmd: &str) -> Result<(), String> {
    if let Some(arg) = cmd.strip_prefix("SET charging ") {
        let value = parse_charging_profile(arg)
            .map_err(|_| "charging persistence parse failed".to_string())?;
        if !valid_charging_profile(value) {
            return Err("charging persistence profile invalid".into());
        }
        return mutate_persisted_state(|state| state.charging = value);
    }

    if let Some(arg) = cmd.strip_prefix("SET charging.bypass ") {
        let value = match arg.trim() {
            "1" => 1,
            "0" => 0,
            _ => return Err("bypass charging persistence state invalid".into()),
        };
        return mutate_persisted_state(|state| state.bypass_charging = value);
    }

    if let Some(arg) = cmd.strip_prefix("SET charging.bypass_threshold ") {
        let value = arg
            .trim()
            .parse::<i32>()
            .map_err(|_| "invalid bypass threshold")?;
        if !bypass_policy::valid_threshold(value) {
            return Err("invalid bypass threshold".into());
        }
        return mutate_persisted_state(|state| state.bypass_threshold = value);
    }

    if let Some(rest) = cmd.strip_prefix("SET cpu.gov ") {
        let mut parts = rest.split_whitespace();
        let policy = parts
            .next()
            .ok_or_else(|| "CPU governor persistence policy missing".to_string())?
            .parse::<i32>()
            .map_err(|_| "CPU governor persistence policy invalid".to_string())?;
        let gov = parts.next().unwrap_or("").to_string();
        if gov.is_empty() {
            return Err("CPU governor persistence value missing".into());
        }
        return mutate_persisted_state(|state| match policy {
            0 => state.cpu0 = gov.clone(),
            4 => state.cpu4 = gov.clone(),
            7 => state.cpu7 = gov.clone(),
            _ => {}
        });
    }

    if let Some(arg) = cmd.strip_prefix("SET io.scheduler ") {
        let value = arg.trim().to_string();
        return mutate_persisted_state(|state| state.io = value);
    }

    Ok(())
}

pub(super) fn cleared_device_state() -> PersistedState {
    PersistedState {
        charging: -1,
        touch: -1,
        display_color: -1,
        display_temp: -1,
        sunlight: -1,
        silky: -1,
        video: -1,
        dolby: -1,
        perf: -1,
        cpu_manual: -1,
        gpu_min_freq_mhz: -1,
        gpu_max_freq_mhz: -1,
        gpu_governor: String::new(),
        gpu_ged_boost: -1,
        gpu_power_policy: String::new(),
        zram_size_mb: -1,
        zram_algorithm: String::new(),
        zram_swappiness: -1,
        ..PersistedState::default()
    }
}
