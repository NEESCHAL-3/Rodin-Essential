use crate::activity::HostState;
use crate::ffi::{AChoreographer, AChoreographer_postFrameCallback64, FlutterEngineOnVsync};
use crate::logging::log_str;
use core::ffi::c_void;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicUsize, Ordering};

pub(super) struct VsyncShared {
    pub(super) engine: AtomicUsize,
    pub(super) choreographer: AtomicUsize,
    period_nanos: AtomicI64,
    pub(super) alive: AtomicBool,
    first_logged: AtomicBool,
}

impl VsyncShared {
    pub(super) fn new() -> Self {
        Self {
            engine: AtomicUsize::new(0),
            choreographer: AtomicUsize::new(0),
            period_nanos: AtomicI64::new(8_333_333),
            alive: AtomicBool::new(true),
            first_logged: AtomicBool::new(false),
        }
    }
}

struct VsyncRequest {
    shared: Arc<VsyncShared>,
    baton: isize,
}

unsafe extern "C" fn choreographer_frame_callback(frame_time_nanos: i64, data: *mut c_void) {
    if data.is_null() {
        return;
    }

    let request = unsafe { Box::from_raw(data.cast::<VsyncRequest>()) };

    if !request.shared.alive.load(Ordering::Acquire) {
        return;
    }

    let engine = request.shared.engine.load(Ordering::Acquire);
    if engine == 0 {
        return;
    }

    let period = request.shared.period_nanos.load(Ordering::Acquire).max(1);

    let start = frame_time_nanos.max(0) as u64;
    let target = start.saturating_add(period as u64);

    let result =
        unsafe { FlutterEngineOnVsync(engine as *mut c_void, request.baton, start, target) };

    if !request.shared.first_logged.swap(true, Ordering::AcqRel) {
        log_str(&format!(
            "VSYNC_CHOREOGRAPHER=PASS period_ns={period} rc={result}"
        ));
    }
}

pub(super) unsafe extern "C" fn flutter_vsync_callback(user_data: *mut c_void, baton: isize) {
    if user_data.is_null() {
        return;
    }

    let host = unsafe { &*(user_data.cast::<HostState>()) };
    let shared = host.vsync.clone();

    if !shared.alive.load(Ordering::Acquire) {
        return;
    }

    let choreographer = shared.choreographer.load(Ordering::Acquire);
    if choreographer == 0 {
        log_str("VSYNC_CHOREOGRAPHER=FAIL no instance");
        return;
    }

    let request = Box::new(VsyncRequest { shared, baton });
    let request_ptr = Box::into_raw(request).cast::<c_void>();

    unsafe {
        AChoreographer_postFrameCallback64(
            choreographer as *mut AChoreographer,
            choreographer_frame_callback,
            request_ptr,
        );
    }
}

pub(super) unsafe extern "C" fn refresh_rate_callback(period_nanos: i64, data: *mut c_void) {
    if data.is_null() || period_nanos <= 0 {
        return;
    }

    let shared = unsafe { &*(data.cast::<VsyncShared>()) };
    shared.period_nanos.store(period_nanos, Ordering::Release);
    log_str(&format!("DISPLAY_VSYNC_PERIOD_NS={period_nanos}"));
}
