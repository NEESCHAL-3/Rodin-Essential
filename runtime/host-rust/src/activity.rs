use crate::egl::{
    EglState, WINDOW_FORMAT_RGBA_8888, destroy_egl_all, has_egl_surface, init_egl,
    present_launch_background, retire_egl_surface,
};
use crate::engine::{send_flutter_lifecycle, send_flutter_settings, send_metrics, start_flutter};
use crate::ffi::{
    AChoreographer, AChoreographer_getInstance, AChoreographer_registerRefreshRateCallback,
    AChoreographer_unregisterRefreshRateCallback, ANativeActivity, ANativeWindow,
    ANativeWindow_acquire, ANativeWindow_release, ANativeWindow_setBuffersGeometry,
    FlutterEngineNotifyLowMemoryWarning, FlutterEngineScheduleFrame, FlutterEngineShutdown,
    dlclose,
};
use crate::input::{
    InputWorker, on_input_queue_created, on_input_queue_destroyed, stop_input_worker,
};
use crate::jni_activity::{
    rodin_haptic_init, rodin_photo_init, rodin_photo_refresh_permission,
    rodin_prepare_launch_window,
};
use crate::logging::log_str;
use crate::vsync::{VsyncShared, refresh_rate_callback};
use crate::{backend_bridge, platform_bridge};
use core::ffi::{c_int, c_void};
use core::ptr;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};

// The callback table borrows this allocation through ANativeActivity::instance.
// Destruction stops the input worker and detaches engine and vsync work before
// clearing the framework pointer and freeing the allocation.
pub(super) struct HostState {
    pub(super) window: Mutex<usize>,
    pub(super) engine: Mutex<usize>,
    pub(super) app_handle: Mutex<usize>,
    pub(super) input_worker: Mutex<Option<InputWorker>>,
    pub(super) egl: Mutex<EglState>,
    pub(super) vsync: Arc<VsyncShared>,
    pub(super) first_frame_logged: AtomicBool,
    pub(super) first_input_logged: AtomicBool,
}

impl HostState {
    fn new() -> Self {
        Self {
            window: Mutex::new(0),
            engine: Mutex::new(0),
            app_handle: Mutex::new(0),
            input_worker: Mutex::new(None),
            egl: Mutex::new(EglState::default()),
            vsync: Arc::new(VsyncShared::new()),
            first_frame_logged: AtomicBool::new(false),
            first_input_logged: AtomicBool::new(false),
        }
    }
}

pub(super) fn input_engine(state: *mut HostState) -> usize {
    if state.is_null() {
        return 0;
    }

    let guard = match unsafe { &*state }.engine.lock() {
        Ok(guard) => guard,
        Err(poisoned) => poisoned.into_inner(),
    };

    *guard
}

unsafe extern "C" fn on_configuration_changed(activity: *mut ANativeActivity) {
    log_str("onConfigurationChanged");

    if activity.is_null() {
        return;
    }

    let state = unsafe { (*activity).instance.cast::<HostState>() };

    unsafe {
        send_metrics(activity, state);
        send_flutter_settings(activity, state);
    }

    let engine = input_engine(state);

    if engine != 0 {
        let rc = unsafe { FlutterEngineScheduleFrame(engine as *mut c_void) };

        log_str(&format!("CONFIGURATION_FRAME_SCHEDULE rc={rc}"));
    }
}

unsafe fn replace_window(state: *mut HostState, window: *mut ANativeWindow) {
    if state.is_null() {
        return;
    }

    if !window.is_null() {
        unsafe {
            ANativeWindow_acquire(window);
            ANativeWindow_setBuffersGeometry(window, 0, 0, WINDOW_FORMAT_RGBA_8888);
        }
    }

    let old = {
        let mut guard = match unsafe { &*state }.window.lock() {
            Ok(guard) => guard,
            Err(poisoned) => poisoned.into_inner(),
        };

        let old = *guard;
        *guard = window as usize;
        old
    };

    if old != 0 {
        unsafe { ANativeWindow_release(old as *mut ANativeWindow) };
    }
}

unsafe extern "C" fn on_start(_: *mut ANativeActivity) {
    log_str("onStart");
}

unsafe extern "C" fn on_resume(activity: *mut ANativeActivity) {
    rodin_photo_refresh_permission(activity);
    log_str("onResume");

    if activity.is_null() {
        return;
    }
    let state = unsafe { (*activity).instance.cast::<HostState>() };
    // During a normal foreground recreation onResume arrives before the new
    // ANativeWindow. Resume Flutter only when an onscreen surface is ready.

    if has_egl_surface(state) {
        unsafe {
            send_flutter_settings(activity, state);
            send_flutter_lifecycle(state, "resumed");
        }
    }
}

unsafe extern "C" fn on_pause(activity: *mut ANativeActivity) {
    log_str("onPause");

    if activity.is_null() {
        return;
    }
    let state = unsafe { (*activity).instance.cast::<HostState>() };
    unsafe { send_flutter_lifecycle(state, "inactive") };
}

unsafe extern "C" fn on_stop(activity: *mut ANativeActivity) {
    log_str("onStop");

    if activity.is_null() {
        return;
    }
    let state = unsafe { (*activity).instance.cast::<HostState>() };
    unsafe { send_flutter_lifecycle(state, "paused") };
}

unsafe extern "C" fn on_window_focus_changed(activity: *mut ANativeActivity, focused: c_int) {
    log_str(&format!("window focus={focused}"));

    if activity.is_null() {
        return;
    }
    let state = unsafe { (*activity).instance.cast::<HostState>() };
    if focused == 0 {
        unsafe { send_flutter_lifecycle(state, "inactive") };
    } else if has_egl_surface(state) {
        unsafe { send_flutter_lifecycle(state, "resumed") };
    }
}

unsafe extern "C" fn on_window_created(activity: *mut ANativeActivity, window: *mut ANativeWindow) {
    log_str("native window created");

    if activity.is_null() {
        return;
    }

    let state = unsafe { (*activity).instance.cast::<HostState>() };

    unsafe { replace_window(state, window) };

    if let Err(error) = unsafe { init_egl(state, window) } {
        log_str(&format!("EGL_INIT=FAIL {error}"));
        return;
    }

    // Only a cold engine needs the temporary launch frame. On return from
    // Recents the raster thread still owns its context and will draw the
    // retained Flutter scene into the replacement surface.
    if input_engine(state) == 0 {
        unsafe { present_launch_background(state, window) };
    }

    match unsafe { start_flutter(activity, state) } {
        Ok(()) => {
            unsafe { send_metrics(activity, state) };
            unsafe { send_flutter_lifecycle(state, "resumed") };

            let engine = input_engine(state);
            if engine != 0 {
                let rc = unsafe { FlutterEngineScheduleFrame(engine as *mut c_void) };
                log_str(&format!("EGL_FOREGROUND_FRAME_SCHEDULE=PASS rc={rc}"));
            }
        }
        Err(error) => log_str(&format!("FLUTTER_START=FAIL {error}")),
    }
}

unsafe extern "C" fn on_window_resized(activity: *mut ANativeActivity, window: *mut ANativeWindow) {
    log_str("native window resized");

    if activity.is_null() {
        return;
    }

    let state = unsafe { (*activity).instance.cast::<HostState>() };

    unsafe { replace_window(state, window) };
    unsafe { send_metrics(activity, state) };
}

unsafe extern "C" fn on_window_redraw(activity: *mut ANativeActivity, _: *mut ANativeWindow) {
    if activity.is_null() {
        return;
    }

    let state = unsafe { (*activity).instance.cast::<HostState>() };
    if state.is_null() {
        return;
    }

    let engine = {
        let guard = match unsafe { &*state }.engine.lock() {
            Ok(guard) => guard,
            Err(poisoned) => poisoned.into_inner(),
        };
        *guard
    };

    if engine != 0 {
        unsafe { FlutterEngineScheduleFrame(engine as *mut c_void) };
    }
}

unsafe extern "C" fn on_window_destroyed(activity: *mut ANativeActivity, _: *mut ANativeWindow) {
    log_str("native window destroyed");

    if activity.is_null() {
        return;
    }

    let state = unsafe { (*activity).instance.cast::<HostState>() };

    // Stop Dart frame production before detaching the native surface. Any
    // already in-flight raster frame is still safe because the old EGLSurface
    // is retired, not destroyed from this platform thread.
    unsafe { send_flutter_lifecycle(state, "paused") };
    unsafe { retire_egl_surface(state) };
    unsafe { replace_window(state, ptr::null_mut()) };
}

unsafe extern "C" fn on_low_memory(activity: *mut ANativeActivity) {
    log_str("onLowMemory");

    if activity.is_null() {
        return;
    }

    let state = unsafe { (*activity).instance.cast::<HostState>() };
    if state.is_null() {
        return;
    }

    let engine = {
        let guard = match unsafe { &*state }.engine.lock() {
            Ok(guard) => guard,
            Err(poisoned) => poisoned.into_inner(),
        };
        *guard
    };

    if engine != 0 {
        unsafe {
            FlutterEngineNotifyLowMemoryWarning(engine as *mut c_void);
        }
    }
}

unsafe extern "C" fn on_destroy(activity: *mut ANativeActivity) {
    log_str("onDestroy");
    platform_bridge::clear();

    if activity.is_null() {
        return;
    }

    let state = unsafe { (*activity).instance.cast::<HostState>() };

    if state.is_null() {
        return;
    }

    stop_input_worker(state);
    unsafe { send_flutter_lifecycle(state, "detached") };

    let shared = unsafe { &*state }.vsync.clone();
    shared.alive.store(false, Ordering::Release);

    let choreographer = shared.choreographer.swap(0, Ordering::AcqRel);
    if choreographer != 0 {
        unsafe {
            AChoreographer_unregisterRefreshRateCallback(
                choreographer as *mut AChoreographer,
                refresh_rate_callback,
                Arc::as_ptr(&shared) as *mut c_void,
            );
        }
    }

    let engine = {
        let mut guard = match unsafe { &*state }.engine.lock() {
            Ok(guard) => guard,
            Err(poisoned) => poisoned.into_inner(),
        };
        let engine = *guard;
        *guard = 0;
        engine
    };

    if engine != 0 {
        shared.engine.store(0, Ordering::Release);
        let result = unsafe { FlutterEngineShutdown(engine as *mut c_void) };
        log_str(&format!("FlutterEngineShutdown rc={result}"));
    }

    unsafe { destroy_egl_all(state) };
    unsafe { replace_window(state, ptr::null_mut()) };

    let app_handle = {
        let mut guard = match unsafe { &*state }.app_handle.lock() {
            Ok(guard) => guard,
            Err(poisoned) => poisoned.into_inner(),
        };
        let handle = *guard;
        *guard = 0;
        handle
    };

    if app_handle != 0 {
        unsafe {
            dlclose(app_handle as *mut c_void);
        }
    }

    unsafe {
        (*activity).instance = ptr::null_mut();
        drop(Box::from_raw(state));
    }
}

#[unsafe(no_mangle)]
/// Creates the Android native activity and starts the Flutter host.
///
/// # Safety
///
/// Android must pass a valid `ANativeActivity` pointer whose callback table,
/// VM, class reference, asset manager, and paths remain valid for the activity
/// lifecycle. This function must only be invoked by the Android framework.
pub unsafe extern "C" fn ANativeActivity_onCreate(
    activity: *mut ANativeActivity,
    _saved_state: *mut c_void,
    _saved_state_size: usize,
) {
    log_str("ANativeActivity_onCreate entry");

    if activity.is_null() {
        log_str("activity pointer is null");
        return;
    }

    // Connect in parallel with EGL and Flutter initialization. The daemon is
    // independent of this Activity; reopening only reconnects its client.
    backend_bridge::rodin_backend_start();
    platform_bridge::init(activity);
    rodin_prepare_launch_window(activity);
    rodin_photo_init(activity);
    rodin_haptic_init(activity);
    log_str("ANativeActivity_onCreate");

    let callbacks = unsafe { (*activity).callbacks };

    if callbacks.is_null() {
        log_str("callback table is null");
        return;
    }

    let state = Box::new(HostState::new());
    let state_ptr = Box::into_raw(state);

    unsafe {
        (*activity).instance = state_ptr.cast();

        let choreographer = AChoreographer_getInstance();
        if !choreographer.is_null() {
            let state_ref: &HostState = &*state_ptr;

            state_ref
                .vsync
                .choreographer
                .store(choreographer as usize, Ordering::Release);

            AChoreographer_registerRefreshRateCallback(
                choreographer,
                refresh_rate_callback,
                Arc::as_ptr(&state_ref.vsync) as *mut c_void,
            );

            log_str("ACHOREOGRAPHER=READY");
        } else {
            log_str("ACHOREOGRAPHER=FAIL");
        }

        (*callbacks).on_start = Some(on_start);
        (*callbacks).on_resume = Some(on_resume);
        (*callbacks).on_pause = Some(on_pause);
        (*callbacks).on_stop = Some(on_stop);
        (*callbacks).on_destroy = Some(on_destroy);
        (*callbacks).on_window_focus_changed = Some(on_window_focus_changed);
        (*callbacks).on_native_window_created = Some(on_window_created);
        (*callbacks).on_native_window_resized = Some(on_window_resized);
        (*callbacks).on_native_window_redraw_needed = Some(on_window_redraw);
        (*callbacks).on_native_window_destroyed = Some(on_window_destroyed);
        (*callbacks).on_input_queue_created = Some(on_input_queue_created);
        (*callbacks).on_input_queue_destroyed = Some(on_input_queue_destroyed);
        (*callbacks).on_configuration_changed = Some(on_configuration_changed);
        (*callbacks).on_low_memory = Some(on_low_memory);
    }

    log_str("native callbacks installed");
}
