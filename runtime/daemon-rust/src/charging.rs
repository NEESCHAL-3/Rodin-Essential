use crate::bypass_policy;
use crate::persistence::{mutate_persisted_state, persisted_state};
use crate::system_io::{read_trimmed, write_verified};
#[cfg(target_os = "android")]
use crate::{
    ipc::{SOCK_CLOEXEC, bind, close, socket},
    service_control,
};
#[cfg(target_os = "android")]
use std::ffi::c_void;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicI32, Ordering};
use std::sync::{Condvar, Mutex, OnceLock};
use std::time::{Duration, Instant};

#[cfg(target_os = "android")]
const AF_NETLINK: i32 = 16;

#[cfg(target_os = "android")]
const SOCK_DGRAM: i32 = 2;

#[cfg(target_os = "android")]
const NETLINK_KOBJECT_UEVENT: i32 = 15;

#[repr(C)]
#[cfg(target_os = "android")]
struct SockAddrNl {
    nl_family: u16,
    nl_pad: u16,
    nl_pid: u32,
    nl_groups: u32,
}

#[cfg(target_os = "android")]
unsafe extern "C" {
    fn recv(fd: i32, buf: *mut c_void, len: usize, flags: i32) -> isize;
}

const RODIN_MAX_FCC_UA: i64 = 22_000_000;
const BYPASS_CHARGING_PATHS: [&str; 2] = [
    "/sys/class/power_supply/battery/bypass_charging",
    "/sys/class/power_supply/battery/bypass_charge",
];

static CHARGING_LAST_USB_ONLINE: AtomicI32 = AtomicI32::new(-1);
pub(super) static CHARGING_BOOT_RESTORE_DONE: AtomicI32 = AtomicI32::new(0);

pub(super) fn charging_path() -> PathBuf {
    PathBuf::from("/sys/class/power_supply/usb/sic_mode")
}

pub(super) fn charging_fcc_path() -> Option<PathBuf> {
    [
        "/sys/class/power_supply/battery/constant_charge_current",
        "/sys/class/power_supply/bms/constant_charge_current",
    ]
    .into_iter()
    .map(PathBuf::from)
    .find(|path| path.exists())
}

pub(super) fn bypass_charging_path() -> Option<PathBuf> {
    let capability = Path::new("/sys/class/power_supply/battery/bypass_charging_supported");
    if !Path::new("/sys/class/power_supply/battery/bypass_charging_active").exists()
        || read_trimmed(capability)
            .ok()
            .and_then(|value| parse_kernel_bool(&value))
            != Some(true)
    {
        return None;
    }
    BYPASS_CHARGING_PATHS
        .into_iter()
        .map(PathBuf::from)
        .find(|path| path.exists())
}

pub(super) fn parse_kernel_bool(value: &str) -> Option<bool> {
    match value.trim().to_ascii_lowercase().as_str() {
        "1" | "y" | "yes" | "true" | "on" | "enabled" => Some(true),
        "0" | "n" | "no" | "false" | "off" | "disabled" => Some(false),
        _ => None,
    }
}

pub(super) fn bypass_charging_state() -> i32 {
    bypass_charging_path()
        .and_then(|path| read_trimmed(path).ok())
        .and_then(|value| parse_kernel_bool(&value))
        .map(i32::from)
        .unwrap_or(-1)
}

pub(super) fn apply_bypass_charging(enabled: bool) -> Result<(), String> {
    let path = bypass_charging_path()
        .ok_or_else(|| "bypass charging is not supported by this kernel".to_string())?;
    // The OEM driver restarts its neutral-current observation on a write,
    // including a repeated enable. Reads, page changes and wake restoration
    // must not restart that hardware settling interval.
    if read_trimmed(&path)
        .ok()
        .and_then(|value| parse_kernel_bool(&value))
        == Some(enabled)
    {
        return Ok(());
    }
    let requested = if enabled { "1" } else { "0" };
    let readback = write_verified(&path, requested)?;
    let actual = parse_kernel_bool(&readback)
        .ok_or_else(|| format!("bypass charging readback is invalid: {readback}"))?;
    if actual != enabled {
        return Err(format!(
            "bypass charging verify failed: requested {}, live {}",
            i32::from(enabled),
            i32::from(actual)
        ));
    }
    Ok(())
}

#[derive(Default)]
struct BypassPolicyRuntime {
    selection: Option<(bool, i32)>,
    held: bool,
    last_write: Option<Instant>,
}

static BYPASS_POLICY: OnceLock<Mutex<BypassPolicyRuntime>> = OnceLock::new();
static BYPASS_TRANSACTION: Mutex<()> = Mutex::new(());
pub(super) static BYPASS_POLICY_ERROR: AtomicI32 = AtomicI32::new(0);
static BYPASS_MONITOR_DIRTY: Mutex<bool> = Mutex::new(true);
static BYPASS_MONITOR_WAKE: Condvar = Condvar::new();

pub(super) fn wake_bypass_monitor() {
    *BYPASS_MONITOR_DIRTY
        .lock()
        .expect("bypass monitor poisoned") = true;
    BYPASS_MONITOR_WAKE.notify_one();
}

fn reconcile_bypass(enabled: bool, threshold: i32, explicit: bool) -> Result<(), String> {
    let mut policy = BYPASS_POLICY
        .get_or_init(|| Mutex::new(BypassPolicyRuntime::default()))
        .lock()
        .map_err(|_| "bypass policy lock poisoned".to_string())?;
    let live = bypass_charging_state();
    if live < 0 {
        return Err("bypass charging is not supported by this kernel".into());
    }
    if policy.selection != Some((enabled, threshold)) {
        // Recover the threshold latch from the real hardware after a daemon
        // restart, rather than briefly resuming charging in its release band.
        policy.held = live == 1;
        policy.selection = Some((enabled, threshold));
    }
    let desired = bypass_policy::target(
        enabled,
        threshold,
        battery("capacity").parse::<i32>().ok(),
        policy.held,
    )?;
    let transition = desired != policy.held;
    if live != i32::from(desired) {
        // Events drive normal transitions. Bound retries of a vendor conflict;
        // never run a sysfs write loop or restart an unchanged request.
        if !explicit
            && !transition
            && policy
                .last_write
                .is_some_and(|time| time.elapsed() < Duration::from_secs(5))
        {
            return Ok(());
        }
        policy.last_write = Some(Instant::now());
        apply_bypass_charging(desired)?;
    }
    policy.held = desired;
    BYPASS_POLICY_ERROR.store(0, Ordering::Release);
    Ok(())
}

pub(super) fn maintain_bypass_policy() {
    let _transaction = BYPASS_TRANSACTION
        .lock()
        .expect("bypass transaction poisoned");
    let state = persisted_state().lock().ok().map(|state| state.clone());
    if let Some(state) = state.filter(|state| state.bypass_charging == 1) {
        if let Err(error) = reconcile_bypass(true, state.bypass_threshold, false) {
            if BYPASS_POLICY_ERROR.swap(1, Ordering::AcqRel) == 0 {
                eprintln!("RODIN_BYPASS_POLICY_FAIL {error}");
            }
        }
    }
}

pub(super) fn configure_bypass(
    enabled: Option<bool>,
    threshold: Option<i32>,
) -> Result<(), String> {
    let _transaction = BYPASS_TRANSACTION
        .lock()
        .map_err(|_| "bypass transaction poisoned")?;
    let old = persisted_state()
        .lock()
        .map_err(|_| "persisted state poisoned")?
        .clone();
    let threshold_only = enabled.is_none();
    let enabled = enabled.unwrap_or(old.bypass_charging == 1);
    let threshold = threshold.unwrap_or(old.bypass_threshold);
    if !bypass_policy::valid_threshold(threshold) {
        return Err("invalid bypass threshold".into());
    }
    if threshold_only && !enabled {
        if bypass_charging_path().is_none() {
            return Err("bypass charging is not supported by this kernel".into());
        }
        // Selecting a future threshold while OFF must not change hardware.
        return mutate_persisted_state(|state| state.bypass_threshold = threshold);
    }
    if enabled && old.bypass_charging != 1 && old.charging > 0 && charging_fcc_path().is_some() {
        // While armed, threshold charging belongs to OEM, not a saved watt tier.
        apply_charging_profile(0)?;
    }
    reconcile_bypass(enabled, threshold, true)?;
    if let Err(error) = mutate_persisted_state(|state| {
        state.bypass_charging = i32::from(enabled);
        state.bypass_threshold = threshold;
    }) {
        let _ = reconcile_bypass(old.bypass_charging == 1, old.bypass_threshold, true);
        return Err(error);
    }
    if !enabled && old.bypass_charging == 1 && charging_fcc_path().is_some() {
        apply_charging_profile(normalize_charging_profile(old.charging))?;
    }
    wake_bypass_monitor();
    Ok(())
}

pub(super) fn parse_charging_profile(raw: &str) -> Result<i32, std::num::ParseIntError> {
    match raw.trim() {
        "standard" | "adaptive" => Ok(0),
        "boost" => Ok(90),
        numeric => numeric.parse(),
    }
}

pub(super) fn valid_charging_profile(profile: i32) -> bool {
    matches!(profile, 0 | 25 | 33 | 65 | 85 | 90)
}

pub(super) fn normalize_charging_profile(profile: i32) -> i32 {
    match profile {
        // v1.18.x stored the old boost switch as 8. Preserve that intent as
        // the full Rodin charging tier after upgrading.
        8 => 90,
        value if valid_charging_profile(value) => value,
        _ => 0,
    }
}

pub(super) fn charging_profile_fcc_ua(profile: i32) -> Option<i64> {
    match profile {
        25 => Some(6_111_000),
        33 => Some(8_067_000),
        65 => Some(15_889_000),
        85 => Some(20_778_000),
        90 => Some(RODIN_MAX_FCC_UA),
        _ => None,
    }
}

fn write_charging_if_present(path: &Path, value: &str) -> Result<Option<String>, String> {
    if path.exists() {
        write_verified(path, value).map(Some)
    } else {
        Ok(None)
    }
}

pub(super) fn apply_charging_profile(profile: i32) -> Result<(), String> {
    if !valid_charging_profile(profile) {
        return Err("invalid charging profile".into());
    }

    let fcc_path = charging_fcc_path()
        .ok_or_else(|| "Rodin FCC charging control is unavailable".to_string())?;

    if profile == 0 {
        // Release any Rodin Essential ceiling once, then return ownership to
        // the ROM and charger controller. This does not touch thermal_remove,
        // JEITA, OVP/OCP, or any charger-IC emergency protection.
        let _ = write_charging_if_present(&charging_path(), "0")?;
        let _ = write_verified(&fcc_path, &RODIN_MAX_FCC_UA.to_string())?;
        CHARGING_LAST_USB_ONLINE.store(
            usb("online").parse::<i32>().unwrap_or(-1),
            Ordering::Release,
        );
        return Ok(());
    }

    let target = charging_profile_fcc_ua(profile)
        .ok_or_else(|| "charging profile has no FCC mapping".to_string())?;

    // Establish the current ceiling before requesting Xiaomi's authenticated
    // fast-charge path. A lower immediate readback is valid battery/charger
    // taper; a value above the requested ceiling is not.
    let actual = write_verified(&fcc_path, &target.to_string())?
        .parse::<i64>()
        .map_err(|_| "charging FCC readback is invalid".to_string())?;
    if actual > target {
        return Err(format!(
            "charging FCC verify failed: requested <= {target}, live {actual}"
        ));
    }

    let _ = write_charging_if_present(&charging_path(), "8")?;
    CHARGING_LAST_USB_ONLINE.store(
        usb("online").parse::<i32>().unwrap_or(-1),
        Ordering::Release,
    );
    Ok(())
}

#[cfg(target_os = "android")]
fn maintain_charging_state(profile: i32, bypass_charging: i32) -> Result<(), String> {
    let profile = normalize_charging_profile(profile);
    let online = usb("online").parse::<i32>().unwrap_or(-1);
    let previous_online = CHARGING_LAST_USB_ONLINE.swap(online, Ordering::AcqRel);

    if bypass_charging == 1 {
        maintain_bypass_policy();
        if previous_online != online {
            wake_bypass_monitor();
        }
        return Ok(());
    }
    if online != 1 || previous_online == 1 {
        return Ok(());
    }

    if profile != 0 {
        apply_charging_profile(profile)?;
    }

    Ok(())
}

pub(super) fn normalize_reported_power_w(raw: i64) -> i32 {
    if raw <= 0 {
        -1
    } else if raw <= 500 {
        raw as i32
    } else if raw <= 500_000 {
        (raw / 1_000) as i32
    } else {
        (raw / 1_000_000) as i32
    }
}

pub(super) fn charging_adapter_watts() -> i32 {
    [usb("apdo_max"), usb("power_max"), bms("adapting_power")]
        .into_iter()
        .filter_map(|value| value.parse::<i64>().ok())
        .map(normalize_reported_power_w)
        .max()
        .unwrap_or(-1)
}

pub(super) fn battery(name: &str) -> String {
    read_trimmed(format!("/sys/class/power_supply/battery/{name}"))
        .unwrap_or_else(|_| "NA".to_string())
}

pub(super) fn usb(name: &str) -> String {
    read_trimmed(format!("/sys/class/power_supply/usb/{name}")).unwrap_or_else(|_| "NA".to_string())
}

fn bms(name: &str) -> String {
    read_trimmed(format!("/sys/class/power_supply/bms/{name}")).unwrap_or_else(|_| "NA".to_string())
}

#[cfg(target_os = "android")]
fn observe_bypass_telemetry() {
    maintain_bypass_policy();
    let enabled = persisted_state()
        .lock()
        .ok()
        .is_some_and(|state| state.bypass_charging == 1);
    if !enabled {
        return;
    }
    if read_trimmed(Path::new("/sys/class/power_supply/usb/online")).as_deref() != Ok("1") {
        return;
    }
    // Keep the kernel's measured confirmation independent of UI readers.
    // This is observation only: no SET command, sysfs write, or reapplication.
    let _ = read_trimmed(Path::new(
        "/sys/class/power_supply/battery/bypass_charging_active",
    ));
}

#[cfg(target_os = "android")]
pub(super) fn bypass_monitor_loop() {
    let mut interval = Duration::from_secs(60);
    loop {
        let dirty = BYPASS_MONITOR_DIRTY
            .lock()
            .expect("bypass monitor poisoned");
        let (mut dirty, _) = BYPASS_MONITOR_WAKE
            .wait_timeout_while(dirty, interval, |dirty| !*dirty)
            .expect("bypass monitor poisoned");
        *dirty = false;
        drop(dirty);
        let _gate = service_control::GATE.read().expect("service gate poisoned");
        let enabled = persisted_state()
            .lock()
            .ok()
            .is_some_and(|state| state.bypass_charging == 1);
        interval = if enabled && usb("online") == "1" {
            Duration::from_secs(1)
        } else {
            Duration::from_secs(60)
        };
        if service_control::active() && enabled {
            // This independent reader cannot be delayed by unrelated display,
            // touch, or GPU restoration work. Reads never rewrite the request.
            observe_bypass_telemetry();
        }
    }
}

#[cfg(target_os = "android")]
pub(super) fn charging_power_supply_event_loop() {
    loop {
        let fd = unsafe {
            socket(
                AF_NETLINK,
                SOCK_DGRAM | SOCK_CLOEXEC,
                NETLINK_KOBJECT_UEVENT,
            )
        };
        if fd < 0 {
            eprintln!(
                "RODIN_CHARGING_UEVENT_SOCKET_FAIL {}",
                std::io::Error::last_os_error()
            );
            std::thread::sleep(Duration::from_secs(2));
            continue;
        }

        let address = SockAddrNl {
            nl_family: AF_NETLINK as u16,
            nl_pad: 0,
            nl_pid: 0,
            nl_groups: 1,
        };
        let bound = unsafe {
            bind(
                fd,
                &address as *const _ as *const c_void,
                std::mem::size_of::<SockAddrNl>() as u32,
            )
        } == 0;
        if !bound {
            eprintln!(
                "RODIN_CHARGING_UEVENT_BIND_FAIL {}",
                std::io::Error::last_os_error()
            );
            unsafe { close(fd) };
            std::thread::sleep(Duration::from_secs(2));
            continue;
        }

        let mut message = [0u8; 4096];
        loop {
            let count = unsafe { recv(fd, message.as_mut_ptr().cast(), message.len(), 0) };
            if count <= 0 {
                break;
            }

            let payload = &message[..count as usize];
            let is_power_supply = payload
                .split(|byte| *byte == 0)
                .any(|field| field == b"SUBSYSTEM=power_supply");
            if !is_power_supply {
                continue;
            }

            let _gate = service_control::GATE.read().expect("service gate poisoned");
            if !service_control::active() {
                continue;
            }
            let (profile, bypass_charging) = persisted_state()
                .lock()
                .ok()
                .map(|state| (state.charging, state.bypass_charging))
                .unwrap_or((0, 0));
            if let Err(error) = maintain_charging_state(profile, bypass_charging) {
                eprintln!("RODIN_CHARGING_UEVENT_APPLY_FAIL {error}");
            }
        }

        unsafe { close(fd) };
        std::thread::sleep(Duration::from_millis(500));
    }
}
