use crate::background::{KEEPALIVE_APPLY_ACK, KEEPALIVE_APPLY_COUNT};
use crate::charging::{
    BYPASS_POLICY_ERROR, battery, bypass_charging_path, bypass_charging_state,
    charging_adapter_watts, charging_fcc_path, charging_path, normalize_charging_profile,
    parse_kernel_bool, usb,
};
use crate::cpu::{
    CORE_CTL_NODE_COUNT, CPU_FREQ_WRITE_ACK, CPU_THERMAL_MODE_ACK, CPU_WRITE_ACK,
    MI_THERMAL_NO_LIMITS_MODE, cpu_freq, cpu_frequency_drift_status, cpu_frequency_table_csv,
    get_cpu_cluster_live_max_freq, get_cpu_cluster_live_min_freq, persisted_cpu_ranges_active,
    policy_governor, read_cpu_online_mask_string, read_mi_thermal_config_mode,
};
use crate::display::{
    DISPLAY_APPLY_ACK, DISPLAY_COLOR_STATE, DISPLAY_DENSITY, DISPLAY_DOLBY_STATE, DISPLAY_HEIGHT,
    DISPLAY_HZ_X10, DISPLAY_MAX_HZ_X10, DISPLAY_NATIVE_DENSITY, DISPLAY_SILKY_STATE,
    DISPLAY_SUNLIGHT_STATE, DISPLAY_TEMP_STATE, DISPLAY_VIDEO_STATE, DISPLAY_WIDTH,
};
use crate::gpu::{
    gpu_get_cur_freq_mhz, gpu_get_ged_boost, gpu_get_governor, gpu_get_loading,
    gpu_get_max_freq_mhz, gpu_get_min_freq_mhz, gpu_get_power_policy, gpu_get_thermal_state,
    gpu_get_uncap_active, gpu_governor,
};
use crate::ipc::{APP_CLIENT_SEEN, APP_CLIENT_TRANSPORT};
use crate::memory::{
    io_scheduler, zram_get_algorithm, zram_get_disksize_mb, zram_get_mm_stat, zram_get_swappiness,
};
use crate::persistence::{PERSISTENCE_LOADED, persisted_state};
use crate::profile::{
    PERFORMANCE_PROFILE_OK, PERFORMANCE_PROFILE_SUPPORTED, PERFORMANCE_PROFILE_VERIFIED,
    PERFORMANCE_STATE,
};
use crate::system_io::{read_i64, read_trimmed, sanitize};
use crate::touch::{
    TOUCH_APPLY_ACK, TOUCH_CONTROL_PATH, TOUCH_INSTANT_RATE, TOUCH_PANEL, TOUCH_STATE,
    TOUCH_SUSTAINED_RATE,
};
use crate::{PROTOCOL_VERSION, bypass_policy, service_control, touch_resampler, vendor_binder};
use std::path::Path;
use std::sync::atomic::Ordering;

fn drift_status(desired: &str, actual: &str) -> i32 {
    if desired.is_empty() {
        -1
    } else if desired == actual {
        0
    } else {
        1
    }
}

fn snapshot_persistence_fields() -> Vec<String> {
    let state = persisted_state()
        .lock()
        .ok()
        .map(|s| s.clone())
        .unwrap_or_default();

    let cpu0_drift = drift_status(&state.cpu0, &policy_governor(0));
    let cpu4_drift = drift_status(&state.cpu4, &policy_governor(4));
    let cpu7_drift = drift_status(&state.cpu7, &policy_governor(7));
    let desired_gpu_governor = if !state.gpu_governor.is_empty() {
        state.gpu_governor.as_str()
    } else {
        state.gpu.as_str()
    };
    let gpu_drift = drift_status(desired_gpu_governor, &gpu_governor());
    let io_drift = drift_status(&state.io, &io_scheduler());
    let cpu_live_min0 = get_cpu_cluster_live_min_freq(0);
    let cpu_live_max0 = get_cpu_cluster_live_max_freq(0);
    let cpu_live_min4 = get_cpu_cluster_live_min_freq(4);
    let cpu_live_max4 = get_cpu_cluster_live_max_freq(4);
    let cpu_live_min7 = get_cpu_cluster_live_min_freq(7);
    let cpu_live_max7 = get_cpu_cluster_live_max_freq(7);
    let cpu_freq_drift0 = cpu_frequency_drift_status(
        state.cpu_min_freq0,
        state.cpu_max_freq0,
        cpu_live_min0,
        cpu_live_max0,
    );
    let cpu_freq_drift4 = cpu_frequency_drift_status(
        state.cpu_min_freq4,
        state.cpu_max_freq4,
        cpu_live_min4,
        cpu_live_max4,
    );
    let cpu_freq_drift7 = cpu_frequency_drift_status(
        state.cpu_min_freq7,
        state.cpu_max_freq7,
        cpu_live_min7,
        cpu_live_max7,
    );
    let cpu_thermal_mode = read_mi_thermal_config_mode().unwrap_or(-1);
    let cpu_thermal_unrestricted = i32::from(
        persisted_cpu_ranges_active(&state) && cpu_thermal_mode == MI_THERMAL_NO_LIMITS_MODE,
    );

    let zram_stat = zram_get_mm_stat();
    let zram_disk_mb = zram_get_disksize_mb();
    let zram_swappiness = zram_get_swappiness();
    let zram_alg = zram_get_algorithm();

    vec![
        "phase=16".to_string(),
        format!("expert_gamut={}", state.expert_gamut),
        format!("expert_1={}", state.expert[0]),
        format!("expert_2={}", state.expert[1]),
        format!("expert_3={}", state.expert[2]),
        format!("expert_4={}", state.expert[3]),
        format!("expert_5={}", state.expert[4]),
        format!("expert_6={}", state.expert[5]),
        format!("expert_7={}", state.expert[6]),
        format!("expert_8={}", state.expert[7]),
        format!(
            "perf_supported={}",
            PERFORMANCE_PROFILE_SUPPORTED.load(Ordering::Acquire)
        ),
        format!(
            "perf_verified={}",
            PERFORMANCE_PROFILE_VERIFIED.load(Ordering::Acquire)
        ),
        format!(
            "perf_verify_ok={}",
            PERFORMANCE_PROFILE_OK.load(Ordering::Acquire)
        ),
        format!(
            "gpu_profile_cpu_isolated={}",
            state.gpu_profile_cpu_isolated
        ),
        format!("cpu_drift0={cpu0_drift}"),
        format!("cpu_drift4={cpu4_drift}"),
        format!("cpu_drift7={cpu7_drift}"),
        format!("gpu_drift={gpu_drift}"),
        format!("io_drift={io_drift}"),
        format!("display_width={}", DISPLAY_WIDTH.load(Ordering::Acquire)),
        format!("display_height={}", DISPLAY_HEIGHT.load(Ordering::Acquire)),
        format!(
            "display_density={}",
            DISPLAY_DENSITY.load(Ordering::Acquire)
        ),
        format!(
            "display_native_density={}",
            DISPLAY_NATIVE_DENSITY.load(Ordering::Acquire)
        ),
        format!("display_hz_x10={}", DISPLAY_HZ_X10.load(Ordering::Acquire)),
        format!(
            "display_max_hz_x10={}",
            DISPLAY_MAX_HZ_X10.load(Ordering::Acquire)
        ),
        format!(
            "persistence_loaded={}",
            PERSISTENCE_LOADED.load(Ordering::Acquire)
        ),
        format!(
            "sunlight_saved={}",
            if state.brightness_prev >= 1 { 1 } else { 0 }
        ),
        format!("display_ack={}", DISPLAY_APPLY_ACK.load(Ordering::Acquire)),
        format!("touch_ack={}", TOUCH_APPLY_ACK.load(Ordering::Acquire)),
        format!("cpu_manual={}", state.cpu_manual),
        format!("cpu_saved_mask={}", state.cpu_online_mask | 0x01),
        format!("cpu_write_ack={}", CPU_WRITE_ACK.load(Ordering::Acquire)),
        format!(
            "core_ctl_nodes={}",
            CORE_CTL_NODE_COUNT.load(Ordering::Acquire)
        ),
        format!(
            "runtime_keepalive_ack={}",
            KEEPALIVE_APPLY_ACK.load(Ordering::Acquire)
        ),
        format!(
            "runtime_keepalive_count={}",
            KEEPALIVE_APPLY_COUNT.load(Ordering::Acquire)
        ),
        format!("zram_size={zram_disk_mb}"),
        format!("zram_orig={}", zram_stat.orig_data_mb),
        format!("zram_compr={}", zram_stat.compr_data_mb),
        format!("zram_used={}", zram_stat.mem_used_mb),
        format!("zram_swappiness={zram_swappiness}"),
        format!("zram_alg={zram_alg}"),
        format!("gpu_load={}", gpu_get_loading()),
        format!("gpu_cur_freq={}", gpu_get_cur_freq_mhz()),
        format!("gpu_min_freq={}", gpu_get_min_freq_mhz()),
        format!("gpu_max_freq={}", gpu_get_max_freq_mhz()),
        format!("gpu_gov={}", gpu_get_governor()),
        format!("gpu_ged_boost={}", gpu_get_ged_boost()),
        format!("gpu_thermal_state={}", gpu_get_thermal_state()),
        format!("gpu_uncap_active={}", gpu_get_uncap_active()),
        format!(
            "gpu_power_policy={}",
            if gpu_get_power_policy() == "always_on" {
                1
            } else {
                0
            }
        ),
        format!("gpu_power_policy_str={}", gpu_get_power_policy()),
        format!("cpu_min0={}", state.cpu_min_freq0),
        format!("cpu_max0={}", state.cpu_max_freq0),
        format!("cpu_min4={}", state.cpu_min_freq4),
        format!("cpu_max4={}", state.cpu_max_freq4),
        format!("cpu_min7={}", state.cpu_min_freq7),
        format!("cpu_max7={}", state.cpu_max_freq7),
        format!("cpu_live_min0={cpu_live_min0}"),
        format!("cpu_live_max0={cpu_live_max0}"),
        format!("cpu_live_min4={cpu_live_min4}"),
        format!("cpu_live_max4={cpu_live_max4}"),
        format!("cpu_live_min7={cpu_live_min7}"),
        format!("cpu_live_max7={cpu_live_max7}"),
        format!(
            "cpu_freq_ack={}",
            CPU_FREQ_WRITE_ACK.load(Ordering::Acquire)
        ),
        format!("cpu_freq_drift0={cpu_freq_drift0}"),
        format!("cpu_freq_drift4={cpu_freq_drift4}"),
        format!("cpu_freq_drift7={cpu_freq_drift7}"),
        format!("cpu_thermal_mode={cpu_thermal_mode}"),
        format!("cpu_thermal_mode_prev={}", state.cpu_thermal_mode_prev),
        format!("cpu_thermal_unrestricted={cpu_thermal_unrestricted}"),
        format!(
            "cpu_thermal_mode_ack={}",
            CPU_THERMAL_MODE_ACK.load(Ordering::Acquire)
        ),
        format!("cpu_avail0={}", cpu_frequency_table_csv(0)),
        format!("cpu_avail4={}", cpu_frequency_table_csv(4)),
        format!("cpu_avail7={}", cpu_frequency_table_csv(7)),
        format!(
            "touch_sustained_rate={}",
            TOUCH_SUSTAINED_RATE.load(Ordering::Acquire)
        ),
        format!(
            "touch_instant_rate={}",
            TOUCH_INSTANT_RATE.load(Ordering::Acquire)
        ),
        format!("touch_panel={}", TOUCH_PANEL.load(Ordering::Acquire)),
        format!(
            "touch_control_path={}",
            TOUCH_CONTROL_PATH.load(Ordering::Acquire)
        ),
        format!(
            "touch_measured_rate_x10={}",
            touch_resampler::measured_hz_x10()
        ),
        format!(
            "touch_source_rate_x10={}",
            touch_resampler::source_measured_hz_x10()
        ),
        format!(
            "touch_measurement_active={}",
            touch_resampler::measurement_active()
        ),
        format!("touch_resampler_ready={}", touch_resampler::ready_hz()),
        format!(
            "touch_resampler_path={}",
            touch_resampler::attachment_path()
        ),
        format!("touch_resampler_error={}", touch_resampler::last_error()),
        format!(
            "touch_physical_frames={}",
            touch_resampler::physical_frames()
        ),
        format!(
            "touch_injected_frames={}",
            touch_resampler::injected_frames()
        ),
    ]
}

pub(super) fn snapshot() -> String {
    let (charging, bypass_saved, bypass_threshold) = persisted_state()
        .lock()
        .ok()
        .map(|state| {
            (
                normalize_charging_profile(state.charging),
                state.bypass_charging,
                state.bypass_threshold,
            )
        })
        .unwrap_or((0, 0, 0));
    let charging_fcc_ua = charging_fcc_path()
        .as_deref()
        .and_then(read_i64)
        .unwrap_or(-1);
    let charging_supported = i32::from(charging_fcc_path().is_some());
    let charging_sic = read_trimmed(charging_path())
        .ok()
        .and_then(|value| value.parse::<i32>().ok())
        .unwrap_or(-1);
    let battery_voltage_uv = battery("voltage_now");
    let battery_current_ua = battery("current_now");
    let bypass_live = bypass_charging_state();
    let bypass_verified = read_trimmed("/sys/class/power_supply/battery/bypass_charging_active")
        .ok()
        .and_then(|value| parse_kernel_bool(&value))
        .map(i32::from)
        .unwrap_or(-1);
    let bypass_phase = bypass_policy::phase(
        bypass_saved == 1,
        bypass_threshold,
        battery("capacity").parse().ok(),
        usb("online").parse().unwrap_or(-1),
        bypass_live,
        bypass_verified,
        battery_current_ua.parse().ok(),
        BYPASS_POLICY_ERROR.load(Ordering::Acquire) == 1,
    );
    let charging_live_mw = battery_voltage_uv
        .parse::<i64>()
        .ok()
        .zip(battery_current_ua.parse::<i64>().ok())
        .map(|(voltage, current)| {
            ((voltage as i128 * (current as i128).abs()) / 1_000_000_000) as i64
        })
        .unwrap_or(-1);
    let touch_hal = if vendor_binder::touch_available()
        || Path::new("/sys/devices/platform/goodix_ts.0/switch_report_rate").exists()
    {
        1
    } else {
        0
    };
    let display_hal = if vendor_binder::display_available() {
        1
    } else {
        0
    };
    let fields = [
        format!("protocol={PROTOCOL_VERSION}"),
        format!(
            "app_client_seen={}",
            APP_CLIENT_SEEN.load(Ordering::Acquire)
        ),
        format!(
            "app_client_transport={}",
            APP_CLIENT_TRANSPORT.load(Ordering::Acquire)
        ),
        format!("charging={charging}"),
        format!("charging_supported={charging_supported}"),
        format!("charging_fcc_ua={charging_fcc_ua}"),
        format!("charging_adapter_w={}", charging_adapter_watts()),
        format!(
            "charging_pd_auth={}",
            usb("pd_authentication").parse::<i32>().unwrap_or(-1)
        ),
        format!(
            "charging_quick_type={}",
            usb("quick_charge_type").parse::<i32>().unwrap_or(-1)
        ),
        format!("charging_sic={charging_sic}"),
        format!("charging_live_mw={charging_live_mw}"),
        format!(
            "bypass_charging_supported={}",
            i32::from(bypass_charging_path().is_some())
        ),
        format!("bypass_charging_state={bypass_live}"),
        format!("bypass_charging_saved={bypass_saved}"),
        format!("bypass_charging_verified={bypass_verified}"),
        format!("bypass_threshold={bypass_threshold}"),
        format!("bypass_phase={bypass_phase}"),
        format!(
            "bypass_error={}",
            BYPASS_POLICY_ERROR.load(Ordering::Acquire)
        ),
        format!("cap={}", sanitize(battery("capacity"))),
        format!("temp={}", sanitize(battery("temp"))),
        format!("voltage={}", sanitize(battery_voltage_uv)),
        format!("current={}", sanitize(battery_current_ua)),
        format!("status={}", sanitize(battery("status"))),
        format!("health={}", sanitize(battery("health"))),
        format!(
            "usb_type={}",
            sanitize({
                let real_type = usb("real_type");
                if real_type != "NA" && !real_type.is_empty() {
                    real_type
                } else {
                    usb("usb_type")
                }
            })
        ),
        format!("service_enabled={}", i32::from(service_control::enabled())),
        format!(
            "service_configured={}",
            i32::from(service_control::configured())
        ),
        format!("usb_online={}", sanitize(usb("online"))),
        format!("cpu_online={}", sanitize(read_cpu_online_mask_string())),
        format!("cpu0={}", sanitize(cpu_freq(0))),
        format!("cpu1={}", sanitize(cpu_freq(1))),
        format!("cpu2={}", sanitize(cpu_freq(2))),
        format!("cpu3={}", sanitize(cpu_freq(3))),
        format!("cpu4={}", sanitize(cpu_freq(4))),
        format!("cpu5={}", sanitize(cpu_freq(5))),
        format!("cpu6={}", sanitize(cpu_freq(6))),
        format!("cpu7={}", sanitize(cpu_freq(7))),
        format!("gov0={}", sanitize(policy_governor(0))),
        format!("gov4={}", sanitize(policy_governor(4))),
        format!("gov7={}", sanitize(policy_governor(7))),
        format!("gpu_gov={}", sanitize(gpu_governor())),
        format!("io={}", sanitize(io_scheduler())),
        format!("touch_hal={touch_hal}"),
        format!("display_hal={display_hal}"),
        format!("touch={}", TOUCH_STATE.load(Ordering::Acquire)),
        format!(
            "display_color={}",
            DISPLAY_COLOR_STATE.load(Ordering::Acquire)
        ),
        format!(
            "display_temp={}",
            DISPLAY_TEMP_STATE.load(Ordering::Acquire)
        ),
        format!(
            "sunlight={}",
            DISPLAY_SUNLIGHT_STATE.load(Ordering::Acquire)
        ),
        format!("silky={}", DISPLAY_SILKY_STATE.load(Ordering::Acquire)),
        format!("video={}", DISPLAY_VIDEO_STATE.load(Ordering::Acquire)),
        format!("dolby={}", DISPLAY_DOLBY_STATE.load(Ordering::Acquire)),
        format!("perf={}", PERFORMANCE_STATE.load(Ordering::Acquire)),
    ];
    format!(
        "{};{}",
        fields.join(";"),
        snapshot_persistence_fields().join(";")
    )
}
