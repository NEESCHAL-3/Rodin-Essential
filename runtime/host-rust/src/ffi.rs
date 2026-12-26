use core::ffi::{c_char, c_int, c_void};

#[repr(C)]
pub struct ARect {
    left: i32,
    top: i32,
    right: i32,
    bottom: i32,
}

#[repr(C)]
pub struct ANativeWindowBuffer {
    width: i32,
    height: i32,
    stride: i32,
    format: i32,
    bits: *mut c_void,
    reserved: [u32; 6],
}

#[repr(C)]
pub struct ANativeActivityCallbacks {
    pub(super) on_start: Option<unsafe extern "C" fn(*mut ANativeActivity)>,
    pub(super) on_resume: Option<unsafe extern "C" fn(*mut ANativeActivity)>,
    on_save_instance_state:
        Option<unsafe extern "C" fn(*mut ANativeActivity, *mut usize) -> *mut c_void>,
    pub(super) on_pause: Option<unsafe extern "C" fn(*mut ANativeActivity)>,
    pub(super) on_stop: Option<unsafe extern "C" fn(*mut ANativeActivity)>,
    pub(super) on_destroy: Option<unsafe extern "C" fn(*mut ANativeActivity)>,
    pub(super) on_window_focus_changed: Option<unsafe extern "C" fn(*mut ANativeActivity, c_int)>,
    pub(super) on_native_window_created:
        Option<unsafe extern "C" fn(*mut ANativeActivity, *mut ANativeWindow)>,
    pub(super) on_native_window_resized:
        Option<unsafe extern "C" fn(*mut ANativeActivity, *mut ANativeWindow)>,
    pub(super) on_native_window_redraw_needed:
        Option<unsafe extern "C" fn(*mut ANativeActivity, *mut ANativeWindow)>,
    pub(super) on_native_window_destroyed:
        Option<unsafe extern "C" fn(*mut ANativeActivity, *mut ANativeWindow)>,
    pub(super) on_input_queue_created:
        Option<unsafe extern "C" fn(*mut ANativeActivity, *mut AInputQueue)>,
    pub(super) on_input_queue_destroyed:
        Option<unsafe extern "C" fn(*mut ANativeActivity, *mut AInputQueue)>,
    on_content_rect_changed: Option<unsafe extern "C" fn(*mut ANativeActivity, *const ARect)>,
    pub(super) on_configuration_changed: Option<unsafe extern "C" fn(*mut ANativeActivity)>,
    pub(super) on_low_memory: Option<unsafe extern "C" fn(*mut ANativeActivity)>,
}

#[repr(C)]
pub struct ANativeActivity {
    pub(super) callbacks: *mut ANativeActivityCallbacks,
    pub(super) vm: *mut c_void,
    pub(super) env: *mut c_void,
    pub(super) clazz: *mut c_void,
    pub(super) internal_data_path: *const c_char,
    external_data_path: *const c_char,
    pub(super) sdk_version: i32,
    pub(super) instance: *mut c_void,
    pub(super) asset_manager: *mut AAssetManager,
    obb_path: *const c_char,
}

#[repr(C)]
pub struct ANativeWindow {
    _private: [u8; 0],
}

#[repr(C)]
pub struct AInputQueue {
    _private: [u8; 0],
}

#[repr(C)]
pub struct AInputEvent {
    _private: [u8; 0],
}

#[repr(C)]
pub struct ALooper {
    _private: [u8; 0],
}

#[repr(C)]
pub struct AChoreographer {
    _private: [u8; 0],
}

#[repr(C)]
pub struct AAssetManager {
    _private: [u8; 0],
}

#[repr(C)]
pub struct AAsset {
    _private: [u8; 0],
}

#[repr(C)]
pub struct AConfiguration {
    _private: [u8; 0],
}

#[link(name = "log")]
unsafe extern "C" {
    pub(super) fn __android_log_write(
        prio: c_int,
        tag: *const c_char,
        text: *const c_char,
    ) -> c_int;
}

#[link(name = "android")]
unsafe extern "C" {
    pub(super) fn ANativeWindow_acquire(window: *mut ANativeWindow);
    pub(super) fn ANativeWindow_release(window: *mut ANativeWindow);
    pub(super) fn ANativeWindow_getWidth(window: *mut ANativeWindow) -> i32;
    pub(super) fn ANativeWindow_getHeight(window: *mut ANativeWindow) -> i32;

    pub(super) fn ANativeWindow_setBuffersGeometry(
        window: *mut ANativeWindow,
        width: i32,
        height: i32,
        format: i32,
    ) -> i32;

    #[allow(dead_code)]
    fn ANativeWindow_lock(
        window: *mut ANativeWindow,
        out_buffer: *mut ANativeWindowBuffer,
        in_out_dirty_bounds: *mut ARect,
    ) -> i32;

    #[allow(dead_code)]
    fn ANativeWindow_unlockAndPost(window: *mut ANativeWindow) -> i32;

    pub(super) fn AAssetManager_open(
        manager: *mut AAssetManager,
        filename: *const c_char,
        mode: c_int,
    ) -> *mut AAsset;

    pub(super) fn AAsset_getLength64(asset: *mut AAsset) -> i64;
    pub(super) fn AAsset_read(asset: *mut AAsset, buf: *mut c_void, count: usize) -> c_int;
    pub(super) fn AAsset_close(asset: *mut AAsset);

    pub(super) fn AConfiguration_new() -> *mut AConfiguration;
    pub(super) fn AConfiguration_delete(config: *mut AConfiguration);
    pub(super) fn AConfiguration_fromAssetManager(
        config: *mut AConfiguration,
        manager: *mut AAssetManager,
    );
    pub(super) fn AConfiguration_getDensity(config: *mut AConfiguration) -> i32;

    pub(super) fn ALooper_prepare(opts: c_int) -> *mut ALooper;
    pub(super) fn ALooper_pollOnce(
        timeout_millis: c_int,
        out_fd: *mut c_int,
        out_events: *mut c_int,
        out_data: *mut *mut c_void,
    ) -> c_int;
    pub(super) fn ALooper_wake(looper: *mut ALooper);

    pub(super) fn AInputQueue_attachLooper(
        queue: *mut AInputQueue,
        looper: *mut ALooper,
        ident: c_int,
        callback: Option<unsafe extern "C" fn(c_int, c_int, *mut c_void) -> c_int>,
        data: *mut c_void,
    );
    pub(super) fn AInputQueue_detachLooper(queue: *mut AInputQueue);
    pub(super) fn AInputQueue_getEvent(
        queue: *mut AInputQueue,
        out_event: *mut *mut AInputEvent,
    ) -> i32;
    pub(super) fn AInputQueue_preDispatchEvent(
        queue: *mut AInputQueue,
        event: *mut AInputEvent,
    ) -> i32;
    pub(super) fn AInputQueue_finishEvent(
        queue: *mut AInputQueue,
        event: *mut AInputEvent,
        handled: c_int,
    );

    pub(super) fn AInputEvent_getType(event: *const AInputEvent) -> i32;
    pub(super) fn AMotionEvent_getAction(event: *const AInputEvent) -> i32;
    pub(super) fn AMotionEvent_getEventTime(event: *const AInputEvent) -> i64;
    pub(super) fn AMotionEvent_getPointerCount(event: *const AInputEvent) -> usize;
    pub(super) fn AMotionEvent_getPointerId(event: *const AInputEvent, pointer_index: usize)
    -> i32;
    pub(super) fn AMotionEvent_getX(event: *const AInputEvent, pointer_index: usize) -> f32;
    pub(super) fn AMotionEvent_getY(event: *const AInputEvent, pointer_index: usize) -> f32;
    pub(super) fn AMotionEvent_getPressure(event: *const AInputEvent, pointer_index: usize) -> f32;

    pub(super) fn AChoreographer_getInstance() -> *mut AChoreographer;
    pub(super) fn AChoreographer_postFrameCallback64(
        choreographer: *mut AChoreographer,
        callback: unsafe extern "C" fn(i64, *mut c_void),
        data: *mut c_void,
    );
    pub(super) fn AChoreographer_registerRefreshRateCallback(
        choreographer: *mut AChoreographer,
        callback: unsafe extern "C" fn(i64, *mut c_void),
        data: *mut c_void,
    );
    pub(super) fn AChoreographer_unregisterRefreshRateCallback(
        choreographer: *mut AChoreographer,
        callback: unsafe extern "C" fn(i64, *mut c_void),
        data: *mut c_void,
    );
}

#[link(name = "EGL")]
unsafe extern "C" {
    pub(super) fn eglGetDisplay(native_display: *mut c_void) -> *mut c_void;
    pub(super) fn eglInitialize(
        display: *mut c_void,
        major: *mut c_int,
        minor: *mut c_int,
    ) -> c_int;
    pub(super) fn eglTerminate(display: *mut c_void) -> c_int;
    pub(super) fn eglBindAPI(api: u32) -> c_int;
    pub(super) fn eglChooseConfig(
        display: *mut c_void,
        attribs: *const c_int,
        configs: *mut *mut c_void,
        config_size: c_int,
        num_config: *mut c_int,
    ) -> c_int;
    pub(super) fn eglGetConfigAttrib(
        display: *mut c_void,
        config: *mut c_void,
        attribute: c_int,
        value: *mut c_int,
    ) -> c_int;
    pub(super) fn eglCreateWindowSurface(
        display: *mut c_void,
        config: *mut c_void,
        native_window: *mut c_void,
        attribs: *const c_int,
    ) -> *mut c_void;
    pub(super) fn eglCreatePbufferSurface(
        display: *mut c_void,
        config: *mut c_void,
        attribs: *const c_int,
    ) -> *mut c_void;
    pub(super) fn eglDestroySurface(display: *mut c_void, surface: *mut c_void) -> c_int;
    pub(super) fn eglCreateContext(
        display: *mut c_void,
        config: *mut c_void,
        share_context: *mut c_void,
        attribs: *const c_int,
    ) -> *mut c_void;
    pub(super) fn eglDestroyContext(display: *mut c_void, context: *mut c_void) -> c_int;
    pub(super) fn eglMakeCurrent(
        display: *mut c_void,
        draw: *mut c_void,
        read: *mut c_void,
        context: *mut c_void,
    ) -> c_int;
    pub(super) fn eglSwapBuffers(display: *mut c_void, surface: *mut c_void) -> c_int;
    pub(super) fn eglSwapInterval(display: *mut c_void, interval: c_int) -> c_int;
    pub(super) fn eglGetError() -> c_int;
    pub(super) fn eglGetProcAddress(procname: *const c_char) -> *const c_void;
}

#[link(name = "GLESv3")]
unsafe extern "C" {
    pub(super) fn glClearColor(red: f32, green: f32, blue: f32, alpha: f32);
    pub(super) fn glClear(mask: u32);
    pub(super) fn glViewport(x: i32, y: i32, width: i32, height: i32);
}

#[link(name = "dl")]
unsafe extern "C" {
    pub(super) fn dlopen(filename: *const c_char, flags: c_int) -> *mut c_void;
    pub(super) fn dlsym(handle: *mut c_void, symbol: *const c_char) -> *mut c_void;
    pub(super) fn dlclose(handle: *mut c_void) -> c_int;
    pub(super) fn dlerror() -> *const c_char;
}

#[link(name = "flutter_engine")]
unsafe extern "C" {
    pub(super) fn FlutterEngineRun(
        version: usize,
        config: *const c_void,
        args: *const c_void,
        user_data: *mut c_void,
        engine_out: *mut *mut c_void,
    ) -> c_int;

    pub(super) fn FlutterEngineShutdown(engine: *mut c_void) -> c_int;

    pub(super) fn FlutterEngineSendWindowMetricsEvent(
        engine: *mut c_void,
        event: *const c_void,
    ) -> c_int;

    pub(super) fn FlutterEngineSendPointerEvent(
        engine: *mut c_void,
        events: *const c_void,
        events_count: usize,
    ) -> c_int;

    pub(super) fn FlutterEngineScheduleFrame(engine: *mut c_void) -> c_int;

    pub(super) fn FlutterEngineOnVsync(
        engine: *mut c_void,
        baton: isize,
        frame_start_time_nanos: u64,
        frame_target_time_nanos: u64,
    ) -> c_int;

    pub(super) fn FlutterEngineNotifyLowMemoryWarning(engine: *mut c_void) -> c_int;

    pub(super) fn FlutterEngineSendPlatformMessage(
        engine: *mut c_void,
        message: *const c_void,
    ) -> c_int;

    pub(super) fn FlutterEngineRunsAOTCompiledDartCode() -> bool;
}
