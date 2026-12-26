#[test]
fn dynamic_tuning_capabilities_parse_and_intersect_options() {
    use std::fs;
    use std::time::{SystemTime, UNIX_EPOCH};

    let parsed =
        crate::memory::available_sysfs_options("none mq-deadline [adios] adios invalid/name");

    assert!(parsed.contains("none"));
    assert!(parsed.contains("mq-deadline"));
    assert!(parsed.contains("adios"));
    assert!(!parsed.contains("invalid/name"));
    assert_eq!(parsed.len(), 3);

    let unique = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_nanos();

    let dir =
        std::env::temp_dir().join(format!("rodin-tuning-test-{}-{unique}", std::process::id()));

    fs::create_dir(&dir).unwrap();

    let first = dir.join("scheduler0");
    let second = dir.join("scheduler1");

    let result = (|| {
        fs::write(&first, "none mq-deadline [adios]")?;
        fs::write(&second, "none [adios] bfq")?;

        let common = crate::memory::common_ufs_schedulers(&[first.clone(), second.clone()]);

        assert_eq!(
            common,
            ["adios".to_string(), "none".to_string()]
                .into_iter()
                .collect()
        );

        fs::remove_file(&second)?;

        let unavailable = crate::memory::common_ufs_schedulers(&[first.clone(), second.clone()]);

        assert!(unavailable.is_empty());

        Ok::<(), std::io::Error>(())
    })();

    let _ = fs::remove_dir_all(&dir);
    result.unwrap();
}

#[test]
fn dynamic_sysfs_options_accept_kernel_names_and_reject_invalid_input() {
    for name in [
        "adios",
        "none",
        "mq-deadline",
        "bfq",
        "schedutil",
        "sugov_ext",
        "performance",
        "conservative",
    ] {
        assert!(
            crate::system_io::valid_sysfs_option(name),
            "rejected: {name}"
        );
    }

    for name in [
        "",
        " ",
        "adios\nperformance",
        "../scheduler",
        "adios;reboot",
        "invalid option",
        "[adios]",
    ] {
        assert!(
            !crate::system_io::valid_sysfs_option(name),
            "accepted: {name}"
        );
    }

    assert!(!crate::system_io::valid_sysfs_option(&"a".repeat(65)));
}

#[test]
fn fresh_and_partial_settings_leave_touch_and_display_to_rom() {
    for raw in ["", "charging=0\n", "touch=0\ndisplay_temp=0\ndolby=7\n"] {
        let state = crate::persistence::parse_persisted_state(raw);
        assert_eq!(state.touch, -1);
        assert_eq!(state.display_color, -1);
        assert_eq!(state.display_temp, -1);
        assert_eq!(state.sunlight, -1);
        assert_eq!(state.silky, -1);
        assert_eq!(state.video, -1);
        assert_eq!(state.dolby, -1);
    }
}

#[test]
fn explicit_touch_and_colour_choices_survive_loading() {
    for profile in 1..=3 {
        let state = crate::persistence::parse_persisted_state(&format!(
            "touch={profile}\ndisplay_color=2\ndisplay_temp=3\nsilky=1\n"
        ));
        assert_eq!(state.touch, profile);
        assert_eq!(state.display_color, 2);
        assert_eq!(state.display_temp, 3);
        assert_eq!(state.silky, 1);
    }
}
#[test]
fn bypass_threshold_migrates_and_validates_without_losing_saved_intent() {
    let legacy = crate::persistence::parse_persisted_state("bypass_charging=1\n");
    assert_eq!(legacy.bypass_threshold, 0);
    assert_eq!(legacy.bypass_charging, 1);
    for threshold in [0, 20, 40, 80, 90] {
        let saved = crate::persistence::parse_persisted_state(&format!(
            "bypass_charging=1\nbypass_threshold={threshold}\n"
        ));
        assert_eq!(saved.bypass_threshold, threshold);
        assert_eq!(saved.bypass_charging, 1);
    }
    assert_eq!(
        crate::persistence::parse_persisted_state("bypass_threshold=50\n").bypass_threshold,
        0
    );
    let reset = crate::persistence::cleared_device_state();
    assert_eq!(reset.bypass_charging, 0);
    assert_eq!(reset.bypass_threshold, 0);
}
#[test]
fn reset_sentinels_survive_state_loading() {
    let state = crate::persistence::parse_persisted_state(
        "charging=-1\ntouch=-1\ndisplay_color=-1\ndisplay_temp=-1\nsunlight=-1\nsilky=-1\nvideo=-1\ndolby=-1\ncpu_manual=-1\nperf=-1\ngpu_profile_cpu_isolated=1\n",
    );
    assert_eq!(state.touch, -1);
    assert_eq!(state.charging, -1);
    assert_eq!(state.cpu_manual, -1);
    assert_eq!(state.display_color, -1);
    assert_eq!(state.perf, -1);
}
#[test]
fn bypass_readback_accepts_explicit_kernel_booleans_only() {
    for value in ["1", " Y\n", "true", "ON", "enabled"] {
        assert_eq!(crate::charging::parse_kernel_bool(value), Some(true));
    }
    for value in ["0", " n\n", "false", "OFF", "disabled"] {
        assert_eq!(crate::charging::parse_kernel_bool(value), Some(false));
    }
    for value in ["", "2", "-1", "unsupported", "1 failed", "charging"] {
        assert_eq!(crate::charging::parse_kernel_bool(value), None);
    }
}

use crate::charging::charging_profile_fcc_ua;
use crate::charging::normalize_charging_profile;
use crate::charging::normalize_reported_power_w;
use crate::charging::parse_charging_profile;
use crate::charging::valid_charging_profile;
use crate::cpu::MI_THERMAL_NO_LIMITS_MODE;
use crate::cpu::cpu_frequency_drift_status;
use crate::cpu::mi_thermal_cpu_limit_request;
use crate::cpu::migrate_legacy_gpu_profile_cpu_state;
use crate::cpu::mtk_powerhal_cpu_range_request;
use crate::cpu::normalize_mi_thermal_config_mode;
use crate::cpu::parse_cpu_frequency_table;
use crate::cpu::parse_cpu_time_in_state;
use crate::cpu::persisted_cpu_ranges_active;
use crate::cpu::valid_mi_thermal_config_mode;
use crate::cpu::validate_cpu_frequency_range_against;
use crate::display::scaled_display_density;
use crate::gpu::gaming_dynamic_target_opp;
use crate::gpu::parse_ged_current_frequency_mhz;
use crate::ipc::AppUidPolicy;
use crate::ipc::client_uid_allowed;
use crate::ipc::package_app_id_from_packages_list;
use crate::ipc::tcp_client_uid_from_table;
use crate::persistence::PersistedState;
use crate::profile::profile_uses_ged_boost;
#[cfg(not(target_os = "android"))]
use crate::system_io::run_process_with_timeout;
use crate::touch::classify_touch_panel_version;
use crate::touch::find_touch_thp_config_offset;
use crate::touch::touch_hal_profile_sequence;

fn put_u16(bytes: &mut [u8], offset: usize, value: u16) {
    bytes[offset..offset + 2].copy_from_slice(&value.to_le_bytes());
}

#[test]
fn module_socket_accepts_only_root_or_the_installed_app_uid() {
    let policy = AppUidPolicy::Enforce(10_321);
    assert!(client_uid_allowed(0, policy));
    assert!(client_uid_allowed(10_321, policy));
    assert!(!client_uid_allowed(10_322, policy));
    assert!(!client_uid_allowed(2_000, policy));
    assert!(!client_uid_allowed(10_321, AppUidPolicy::Reject));
    assert!(client_uid_allowed(10_321, AppUidPolicy::SelinuxOnly));
}

#[test]
fn native_socket_resolves_and_accepts_the_package_app_id_for_every_user() {
    let packages = "android 1000 0 /data/user/0/android platform 0 1 1 1 0\n\
io.github.neeschal.rodinessential 10228 0 /data/user/0/io.github.neeschal.rodinessential default 0 1 1 1 0\n";
    assert_eq!(
        package_app_id_from_packages_list(packages, "io.github.neeschal.rodinessential"),
        Some(10_228)
    );
    let policy = AppUidPolicy::EnforceAppId(10_228);
    assert!(client_uid_allowed(10_228, policy));
    assert!(client_uid_allowed(110_228, policy));
    assert!(!client_uid_allowed(10_229, policy));
    assert_eq!(
        package_app_id_from_packages_list(packages, "missing.package"),
        None
    );
}

#[test]
fn maps_every_charging_profile_to_rodins_verified_fcc_ceiling() {
    assert!(valid_charging_profile(0));
    assert!(valid_charging_profile(25));
    assert!(valid_charging_profile(33));
    assert!(valid_charging_profile(65));
    assert!(valid_charging_profile(85));
    assert!(valid_charging_profile(90));
    assert!(!valid_charging_profile(8));
    assert!(!valid_charging_profile(100));

    assert_eq!(charging_profile_fcc_ua(0), None);
    assert_eq!(charging_profile_fcc_ua(25), Some(6_111_000));
    assert_eq!(charging_profile_fcc_ua(33), Some(8_067_000));
    assert_eq!(charging_profile_fcc_ua(65), Some(15_889_000));
    assert_eq!(charging_profile_fcc_ua(85), Some(20_778_000));
    assert_eq!(charging_profile_fcc_ua(90), Some(22_000_000));
}

#[test]
fn migrates_the_legacy_boost_switch_to_the_full_90_watt_profile() {
    assert_eq!(normalize_charging_profile(8), 90);
    assert_eq!(normalize_charging_profile(33), 33);
    assert_eq!(normalize_charging_profile(-1), 0);
}

#[test]
fn normalizes_common_vendor_power_units_to_watts() {
    assert_eq!(normalize_reported_power_w(90), 90);
    assert_eq!(normalize_reported_power_w(90_000), 90);
    assert_eq!(normalize_reported_power_w(90_000_000), 90);
    assert_eq!(normalize_reported_power_w(0), -1);
}

#[test]
fn resolves_the_loopback_client_uid_from_the_kernel_socket_table() {
    let table = concat!(
        "  sl  local_address rem_address   st tx_queue tr tm->when retrnsmt uid timeout inode\n",
        "   0: 0100007F:02DC 0100007F:C350 01 00000000:00000000 00:00000000 00000000 0 0 100\n",
        "   1: 0100007F:C350 0100007F:02DC 01 00000000:00000000 00:00000000 00000000 10321 0 101\n",
    );
    assert_eq!(tcp_client_uid_from_table(table, 732, 50_000), Some(10_321));
    assert_eq!(tcp_client_uid_from_table(table, 733, 50_000), None);
}

#[cfg(not(target_os = "android"))]
#[test]
fn bounds_external_framework_commands() {
    let output = run_process_with_timeout(
        "/bin/sh",
        &["-c", "printf rodin"],
        std::time::Duration::from_secs(1),
    )
    .unwrap();
    assert!(output.status.success());
    assert_eq!(output.stdout, b"rodin");

    let started = std::time::Instant::now();
    let error =
        run_process_with_timeout("/bin/sleep", &["1"], std::time::Duration::from_millis(25))
            .unwrap_err();
    assert!(error.contains("timed out"));
    assert!(started.elapsed() < std::time::Duration::from_millis(500));
}

#[test]
fn parses_cpu_frequency_table_as_sorted_unique_mhz_opps() {
    assert_eq!(
        parse_cpu_frequency_table("2100000 2000000 1000000 2000000 bad 3250500"),
        vec![1000, 2000, 2100]
    );
}

#[test]
fn parses_only_the_frequency_column_from_time_in_state() {
    assert_eq!(
        parse_cpu_time_in_state("2100000 298\n2000000 15718\n2100000 12\ninvalid\n"),
        vec![2000, 2100]
    );
}

#[test]
fn accepts_only_ordered_frequencies_exposed_by_the_policy() {
    let available = [300, 400, 500, 600, 2100];
    assert!(validate_cpu_frequency_range_against(0, 400, 2100, &available).is_ok());
    assert!(validate_cpu_frequency_range_against(0, 400, 400, &available).is_ok());
    assert!(validate_cpu_frequency_range_against(0, 350, 2100, &available).is_err());
    assert!(validate_cpu_frequency_range_against(0, 2100, 400, &available).is_err());
}

#[test]
fn formats_rodin_vendor_cpu_frequency_requests_per_policy() {
    assert_eq!(mi_thermal_cpu_limit_request(0, 2100), "cpu0 2100000");
    assert_eq!(mi_thermal_cpu_limit_request(4, 3000), "cpu4 3000000");
    assert_eq!(mi_thermal_cpu_limit_request(7, 3250), "cpu7 3250000");
    assert_eq!(
        mtk_powerhal_cpu_range_request(4, 400, 3000),
        "4 400000 3000000"
    );
}

#[test]
fn distinguishes_saved_targets_from_live_frequency_drift() {
    assert_eq!(cpu_frequency_drift_status(-1, -1, 300, 2100), -1);
    assert_eq!(cpu_frequency_drift_status(1200, 1800, 1200, 1800), 0);
    assert_eq!(cpu_frequency_drift_status(1800, 1800, 1200, 1800), 1);
}

#[test]
fn detects_both_rodin_touch_panel_families() {
    assert_eq!(classify_touch_panel_version("driver version: gt9916"), 1);
    assert_eq!(classify_touch_panel_version("Goodix GDIX algorithm"), 1);
    assert_eq!(classify_touch_panel_version("FocalTech FT3683G"), 2);
    assert_eq!(classify_touch_panel_version("unknown panel"), 0);
}

#[test]
fn finds_rodin_thp_timing_block_without_a_fixed_address() {
    let mut bytes = vec![0u8; 0x80];
    let offset = 0x10;
    put_u16(&mut bytes, offset, 135);
    put_u16(&mut bytes, offset + 0x04, 135);
    put_u16(&mut bytes, offset + 0x18, 240);
    put_u16(&mut bytes, offset + 0x1c, 240);
    put_u16(&mut bytes, offset + 0x24, 240);
    put_u16(&mut bytes, offset + 0x28, 650);

    assert_eq!(find_touch_thp_config_offset(&bytes), Some(offset));
}

#[test]
fn keeps_native_touch_profiles_on_distinct_vendor_calibrations() {
    let native_240 = touch_hal_profile_sequence(1).unwrap();
    let native_480 = touch_hal_profile_sequence(2).unwrap();

    assert!(native_240.contains(&(2, 99, true)));
    assert!(!native_240.contains(&(2, 4, false)));
    assert!(native_480.contains(&(2, 4, false)));
    assert!(
        !native_480
            .iter()
            .any(|&(mode, value, _)| mode == 2 && value == 99)
    );
    assert!(native_240.contains(&(202, 1, true)));
    assert!(native_480.contains(&(202, 1, true)));
}

#[test]
fn scales_resolution_density_from_the_rom_native_baseline() {
    assert_eq!(scaled_display_density(520, 1220), 520);
    assert_eq!(scaled_display_density(520, 1080), 460);
    assert_eq!(scaled_display_density(520, 720), 307);
    assert_eq!(scaled_display_density(520, 1440), 614);
    assert_eq!(scaled_display_density(440, 1080), 390);
}

#[test]
fn parses_rodin_ged_current_opp() {
    assert_eq!(parse_ged_current_frequency_mhz("40 260000\n"), Some(260));
    assert_eq!(parse_ged_current_frequency_mhz("0 1300000\n"), Some(1300));
}

#[test]
fn accepts_single_value_frequency_units() {
    assert_eq!(parse_ged_current_frequency_mhz("260000000"), Some(260));
    assert_eq!(parse_ged_current_frequency_mhz("26"), Some(26));
    assert_eq!(parse_ged_current_frequency_mhz("unavailable"), None);
}

#[test]
fn gaming_dynamic_policy_uses_the_full_opp_table() {
    assert_eq!(gaming_dynamic_target_opp(100, 40, 40), 0);
    assert_eq!(gaming_dynamic_target_opp(75, 30, 40), 22);
    assert_eq!(gaming_dynamic_target_opp(60, 30, 40), 26);
    assert_eq!(gaming_dynamic_target_opp(0, 0, 40), 40);
}

#[test]
fn ged_boost_is_owned_only_by_gaming_and_beast() {
    assert!(!profile_uses_ged_boost(0));
    assert!(profile_uses_ged_boost(1));
    assert!(!profile_uses_ged_boost(2));
    assert!(profile_uses_ged_boost(3));
}

#[test]
fn validates_xiaomi_thermal_config_mode_range() {
    assert!(valid_mi_thermal_config_mode(0));
    assert!(valid_mi_thermal_config_mode(MI_THERMAL_NO_LIMITS_MODE));
    assert!(valid_mi_thermal_config_mode(0x800));
    assert!(!valid_mi_thermal_config_mode(-1));
    assert!(!valid_mi_thermal_config_mode(0x801));

    assert_eq!(normalize_mi_thermal_config_mode(-1), Ok(0));
    assert_eq!(normalize_mi_thermal_config_mode(0), Ok(0));
    assert_eq!(
        normalize_mi_thermal_config_mode(MI_THERMAL_NO_LIMITS_MODE),
        Ok(MI_THERMAL_NO_LIMITS_MODE)
    );
    assert!(normalize_mi_thermal_config_mode(-2).is_err());
    assert!(normalize_mi_thermal_config_mode(0x801).is_err());
}

#[test]
fn detects_only_complete_saved_cpu_ranges() {
    let stock = PersistedState::default();
    assert!(!persisted_cpu_ranges_active(&stock));

    let partial = PersistedState {
        cpu_min_freq4: 1200,
        ..PersistedState::default()
    };
    assert!(!persisted_cpu_ranges_active(&partial));

    let exact = PersistedState {
        cpu_min_freq7: 3250,
        cpu_max_freq7: 3250,
        ..PersistedState::default()
    };
    assert!(persisted_cpu_ranges_active(&exact));
}

#[test]
fn migrates_only_the_cpu_signature_written_by_legacy_gpu_profiles() {
    let mut legacy = PersistedState {
        perf: 3,
        gpu_profile_cpu_isolated: 0,
        cpu0: "performance".into(),
        cpu4: "performance".into(),
        cpu7: "performance".into(),
        cpu_min_freq0: 2100,
        cpu_max_freq0: 2100,
        cpu_min_freq4: 3000,
        cpu_max_freq4: 3000,
        cpu_min_freq7: 3250,
        cpu_max_freq7: 3250,
        ..PersistedState::default()
    };

    assert!(migrate_legacy_gpu_profile_cpu_state(&mut legacy));
    assert_eq!(legacy.gpu_profile_cpu_isolated, 1);
    assert!(legacy.cpu0.is_empty());
    assert_eq!(legacy.cpu_min_freq0, -1);
    assert_eq!(legacy.cpu_max_freq7, -1);

    let mut custom = PersistedState {
        perf: 3,
        gpu_profile_cpu_isolated: 0,
        cpu0: "schedutil".into(),
        cpu4: "schedutil".into(),
        cpu7: "schedutil".into(),
        cpu_min_freq0: 600,
        cpu_max_freq0: 1800,
        cpu_min_freq4: 800,
        cpu_max_freq4: 2200,
        cpu_min_freq7: 1200,
        cpu_max_freq7: 2800,
        ..PersistedState::default()
    };

    assert!(!migrate_legacy_gpu_profile_cpu_state(&mut custom));
    assert_eq!(custom.gpu_profile_cpu_isolated, 1);
    assert_eq!(custom.cpu0, "schedutil");
    assert_eq!(custom.cpu_min_freq0, 600);
    assert_eq!(custom.cpu_max_freq7, 2800);
}
#[test]
fn charging_command_aliases_parse_as_their_persisted_numeric_profiles() {
    for (argument, expected) in [
        ("standard", 0),
        (" adaptive ", 0),
        ("boost", 90),
        ("65", 65),
    ] {
        let value = parse_charging_profile(argument).unwrap();
        assert_eq!(value, expected);
        assert!(valid_charging_profile(value));
    }
    assert!(parse_charging_profile("unsupported").is_err());
    assert!(!valid_charging_profile(
        parse_charging_profile("8").unwrap()
    ));
}
