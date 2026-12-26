use crate::activity::{HostState, input_engine};
use crate::assets::prepare_runtime_files;
use crate::egl::{
    egl_clear_current, egl_fbo, egl_make_current, egl_make_resource_current, egl_present,
    egl_proc_resolver,
};
use crate::ffi::{
    AConfiguration_delete, AConfiguration_fromAssetManager, AConfiguration_getDensity,
    AConfiguration_new, ANativeActivity, ANativeWindow, ANativeWindow_getHeight,
    ANativeWindow_getWidth, FlutterEngineRun, FlutterEngineRunsAOTCompiledDartCode,
    FlutterEngineScheduleFrame, FlutterEngineSendPlatformMessage,
    FlutterEngineSendWindowMetricsEvent, dlclose, dlopen, dlsym,
};
use crate::flutter_layout::{
    FLUTTER_OPENGL_RENDERER_CONFIG_SIZE, FLUTTER_PLATFORM_MESSAGE_SIZE, FLUTTER_PROJECT_ARGS_SIZE,
    FLUTTER_RENDERER_CONFIG_SIZE, FLUTTER_WINDOW_METRICS_SIZE, OFF_METRICS_DISPLAY_ID,
    OFF_METRICS_HAS_CONSTRAINTS, OFF_METRICS_HEIGHT, OFF_METRICS_PIXEL_RATIO,
    OFF_METRICS_STRUCT_SIZE, OFF_METRICS_VIEW_ID, OFF_METRICS_WIDTH, OFF_OPENGL_CLEAR_CURRENT,
    OFF_OPENGL_FBO, OFF_OPENGL_FBO_RESET_AFTER_PRESENT, OFF_OPENGL_GL_PROC_RESOLVER,
    OFF_OPENGL_MAKE_CURRENT, OFF_OPENGL_MAKE_RESOURCE_CURRENT, OFF_OPENGL_PRESENT,
    OFF_OPENGL_STRUCT_SIZE, OFF_PLATFORM_MESSAGE_CHANNEL, OFF_PLATFORM_MESSAGE_MESSAGE,
    OFF_PLATFORM_MESSAGE_MESSAGE_SIZE, OFF_PLATFORM_MESSAGE_RESPONSE_HANDLE,
    OFF_PLATFORM_MESSAGE_STRUCT_SIZE, OFF_PROJECT_ASSETS_PATH, OFF_PROJECT_COMMAND_LINE_ARGC,
    OFF_PROJECT_COMMAND_LINE_ARGV, OFF_PROJECT_ENABLE_WIDE_GAMUT, OFF_PROJECT_ICU_DATA_PATH,
    OFF_PROJECT_ISOLATE_DATA, OFF_PROJECT_ISOLATE_DATA_SIZE, OFF_PROJECT_ISOLATE_INSTRUCTIONS,
    OFF_PROJECT_ISOLATE_INSTRUCTIONS_SIZE, OFF_PROJECT_LOG_CALLBACK, OFF_PROJECT_LOG_TAG,
    OFF_PROJECT_PERSISTENT_CACHE_PATH, OFF_PROJECT_SHUTDOWN_VM, OFF_PROJECT_STRUCT_SIZE,
    OFF_PROJECT_VM_DATA, OFF_PROJECT_VM_DATA_SIZE, OFF_PROJECT_VM_INSTRUCTIONS,
    OFF_PROJECT_VM_INSTRUCTIONS_SIZE, OFF_PROJECT_VSYNC_CALLBACK, OFF_RENDERER_OPENGL,
    OFF_RENDERER_TYPE, put_bool, put_f64, put_i32, put_i64, put_u64, put_usize,
};
use crate::jni_activity::rodin_android_user_settings;
use crate::logging::{c_string, dl_error_string, log_str};
use crate::vsync::flutter_vsync_callback;
use core::ffi::{c_char, c_int, c_void};
use core::ptr;
use std::sync::atomic::Ordering;

const FLUTTER_ENGINE_VERSION: usize = 1;
const FLUTTER_RENDERER_OPENGL: i32 = 0;

const RTLD_NOW: c_int = 2;

fn pixel_ratio(activity: *mut ANativeActivity) -> f64 {
    if activity.is_null() {
        return 1.0;
    }

    unsafe {
        let config = AConfiguration_new();

        if config.is_null() {
            return 1.0;
        }

        AConfiguration_fromAssetManager(config, (*activity).asset_manager);
        let density = AConfiguration_getDensity(config);
        AConfiguration_delete(config);

        if density > 0 && density != 0xffff {
            density as f64 / 160.0
        } else {
            1.0
        }
    }
}

fn pixel_ratio_for_window(width: usize, _height: usize, activity: *mut ANativeActivity) -> f64 {
    // Android already publishes the active logical density through the native
    // configuration, including a `wm density` override. Querying the shell
    // wrapper here would block first-frame setup and is forbidden to a normal
    // application domain on enforcing builds.
    let configured_ratio = pixel_ratio(activity);
    if configured_ratio > 1.0 {
        return configured_ratio;
    }

    if width > 0 {
        return (width as f64) / 375.3846;
    }

    configured_ratio
}

pub(super) unsafe fn symbol(handle: *mut c_void, name: &'static [u8]) -> Result<*const u8, String> {
    let symbol = unsafe { dlsym(handle, name.as_ptr().cast()) };

    if symbol.is_null() {
        Err(format!(
            "dlsym {} failed: {}",
            String::from_utf8_lossy(&name[..name.len().saturating_sub(1)]),
            dl_error_string()
        ))
    } else {
        Ok(symbol.cast())
    }
}

unsafe extern "C" fn flutter_log_callback(
    tag: *const c_char,
    message: *const c_char,
    _user_data: *mut c_void,
) {
    let tag = c_string(tag);
    let message = c_string(message);
    log_str(&format!("flutter[{tag}] {message}"));
}

pub(super) unsafe fn send_metrics(activity: *mut ANativeActivity, state: *mut HostState) {
    if activity.is_null() || state.is_null() {
        return;
    }

    let engine_value = {
        let guard = match unsafe { &*state }.engine.lock() {
            Ok(guard) => guard,
            Err(poisoned) => poisoned.into_inner(),
        };
        *guard
    };

    if engine_value == 0 {
        return;
    }

    let window_value = {
        let guard = match unsafe { &*state }.window.lock() {
            Ok(guard) => guard,
            Err(poisoned) => poisoned.into_inner(),
        };
        *guard
    };

    if window_value == 0 {
        return;
    }

    let window = window_value as *mut ANativeWindow;
    let width = unsafe { ANativeWindow_getWidth(window) }.max(0) as usize;
    let height = unsafe { ANativeWindow_getHeight(window) }.max(0) as usize;

    if width == 0 || height == 0 {
        return;
    }

    let ratio = pixel_ratio_for_window(width, height, activity);

    let mut metrics = vec![0u8; FLUTTER_WINDOW_METRICS_SIZE];
    put_usize(
        &mut metrics,
        OFF_METRICS_STRUCT_SIZE,
        FLUTTER_WINDOW_METRICS_SIZE,
    );
    put_usize(&mut metrics, OFF_METRICS_WIDTH, width);
    put_usize(&mut metrics, OFF_METRICS_HEIGHT, height);
    put_f64(&mut metrics, OFF_METRICS_PIXEL_RATIO, ratio);
    put_u64(&mut metrics, OFF_METRICS_DISPLAY_ID, 0);
    put_i64(&mut metrics, OFF_METRICS_VIEW_ID, 0);
    put_bool(&mut metrics, OFF_METRICS_HAS_CONSTRAINTS, false);

    let result = unsafe {
        FlutterEngineSendWindowMetricsEvent(engine_value as *mut c_void, metrics.as_ptr().cast())
    };

    log_str(&format!(
        "window metrics width={width} height={height} ratio={ratio:.3} rc={result}"
    ));
}

pub(super) unsafe fn start_flutter(
    activity: *mut ANativeActivity,
    state: *mut HostState,
) -> Result<(), String> {
    if activity.is_null() || state.is_null() {
        return Err("start_flutter null state".to_string());
    }

    {
        let guard = match unsafe { &*state }.engine.lock() {
            Ok(guard) => guard,
            Err(poisoned) => poisoned.into_inner(),
        };

        if *guard != 0 {
            return Ok(());
        }
    }

    if !unsafe { FlutterEngineRunsAOTCompiledDartCode() } {
        return Err("custom Flutter engine is not running AOT code".to_string());
    }

    let (assets_path, icu_path, cache_path) = prepare_runtime_files(activity)?;

    static LIBAPP: &[u8] = b"libapp.so\0";

    let app_handle = unsafe { dlopen(LIBAPP.as_ptr().cast(), RTLD_NOW) };

    if app_handle.is_null() {
        return Err(format!("dlopen(libapp.so) failed: {}", dl_error_string()));
    }

    // Flutter 3.41+ emits one unified AOT data/text pair. Earlier toolchains
    // emitted separate VM and isolate pairs. The embedder accepts the unified
    // pair for both VM and isolate inputs, matching Dart_LoadELF semantics.
    let unified_data = unsafe { symbol(app_handle, b"_kDartSnapshotData\0") };
    let unified_text = unsafe { symbol(app_handle, b"_kDartSnapshotText\0") };

    let (vm_data, vm_instructions, isolate_data, isolate_instructions) =
        match (unified_data, unified_text) {
            (Ok(data), Ok(text)) => (data, text, data, text),
            _ => {
                let resolve = |name: &'static [u8]| unsafe { symbol(app_handle, name) };
                match (
                    resolve(b"_kDartVmSnapshotData\0"),
                    resolve(b"_kDartVmSnapshotInstructions\0"),
                    resolve(b"_kDartIsolateSnapshotData\0"),
                    resolve(b"_kDartIsolateSnapshotInstructions\0"),
                ) {
                    (Ok(vm_data), Ok(vm_text), Ok(isolate_data), Ok(isolate_text)) => {
                        (vm_data, vm_text, isolate_data, isolate_text)
                    }
                    _ => {
                        unsafe { dlclose(app_handle) };
                        return Err(
                            "libapp.so has no supported Flutter AOT snapshot ABI".to_string()
                        );
                    }
                }
            }
        };

    let mut renderer = vec![0u8; FLUTTER_RENDERER_CONFIG_SIZE];
    put_i32(&mut renderer, OFF_RENDERER_TYPE, FLUTTER_RENDERER_OPENGL);

    let gl_base = OFF_RENDERER_OPENGL;

    put_usize(
        &mut renderer,
        gl_base + OFF_OPENGL_STRUCT_SIZE,
        FLUTTER_OPENGL_RENDERER_CONFIG_SIZE,
    );
    put_usize(
        &mut renderer,
        gl_base + OFF_OPENGL_MAKE_CURRENT,
        egl_make_current as *const () as usize,
    );
    put_usize(
        &mut renderer,
        gl_base + OFF_OPENGL_CLEAR_CURRENT,
        egl_clear_current as *const () as usize,
    );
    put_usize(
        &mut renderer,
        gl_base + OFF_OPENGL_PRESENT,
        egl_present as *const () as usize,
    );
    put_usize(
        &mut renderer,
        gl_base + OFF_OPENGL_FBO,
        egl_fbo as *const () as usize,
    );
    put_usize(
        &mut renderer,
        gl_base + OFF_OPENGL_MAKE_RESOURCE_CURRENT,
        egl_make_resource_current as *const () as usize,
    );
    put_bool(
        &mut renderer,
        gl_base + OFF_OPENGL_FBO_RESET_AFTER_PRESENT,
        false,
    );
    put_usize(
        &mut renderer,
        gl_base + OFF_OPENGL_GL_PROC_RESOLVER,
        egl_proc_resolver as *const () as usize,
    );

    let mut project = vec![0u8; FLUTTER_PROJECT_ARGS_SIZE];

    put_usize(
        &mut project,
        OFF_PROJECT_STRUCT_SIZE,
        FLUTTER_PROJECT_ARGS_SIZE,
    );

    put_usize(
        &mut project,
        OFF_PROJECT_ASSETS_PATH,
        assets_path.as_ptr() as usize,
    );

    put_usize(
        &mut project,
        OFF_PROJECT_ICU_DATA_PATH,
        icu_path.as_ptr() as usize,
    );

    put_usize(&mut project, OFF_PROJECT_VM_DATA, vm_data as usize);
    put_usize(&mut project, OFF_PROJECT_VM_DATA_SIZE, 0);
    put_usize(
        &mut project,
        OFF_PROJECT_VM_INSTRUCTIONS,
        vm_instructions as usize,
    );
    put_usize(&mut project, OFF_PROJECT_VM_INSTRUCTIONS_SIZE, 0);
    put_usize(
        &mut project,
        OFF_PROJECT_ISOLATE_DATA,
        isolate_data as usize,
    );
    put_usize(&mut project, OFF_PROJECT_ISOLATE_DATA_SIZE, 0);
    put_usize(
        &mut project,
        OFF_PROJECT_ISOLATE_INSTRUCTIONS,
        isolate_instructions as usize,
    );
    put_usize(&mut project, OFF_PROJECT_ISOLATE_INSTRUCTIONS_SIZE, 0);

    put_usize(
        &mut project,
        OFF_PROJECT_PERSISTENT_CACHE_PATH,
        cache_path.as_ptr() as usize,
    );

    put_bool(&mut project, OFF_PROJECT_SHUTDOWN_VM, true);

    put_usize(
        &mut project,
        OFF_PROJECT_LOG_CALLBACK,
        flutter_log_callback as *const () as usize,
    );

    static DART_LOG_TAG: &[u8] = b"RodinDart\0";
    put_usize(
        &mut project,
        OFF_PROJECT_LOG_TAG,
        DART_LOG_TAG.as_ptr() as usize,
    );

    put_bool(&mut project, OFF_PROJECT_ENABLE_WIDE_GAMUT, false);

    put_usize(
        &mut project,
        OFF_PROJECT_VSYNC_CALLBACK,
        flutter_vsync_callback as *const () as usize,
    );

    // The production renderer uses the proven EGL/OpenGL/Skia path. Impeller
    // remains disabled until its custom-embedder lifecycle is validated here.
    static EXECUTABLE_NAME: &[u8] = b"rodin_essential\0";
    static ENABLE_IMPELLER: &[u8] = b"--enable-impeller=false\0";

    let command_line_args: [*const c_char; 2] = [
        EXECUTABLE_NAME.as_ptr().cast(),
        ENABLE_IMPELLER.as_ptr().cast(),
    ];

    put_i32(
        &mut project,
        OFF_PROJECT_COMMAND_LINE_ARGC,
        command_line_args.len() as i32,
    );

    put_usize(
        &mut project,
        OFF_PROJECT_COMMAND_LINE_ARGV,
        command_line_args.as_ptr() as usize,
    );

    log_str("IMPELLER_REQUEST=OFF backend=OpenGL/Skia");

    let mut engine: *mut c_void = ptr::null_mut();

    log_str("starting FlutterEngineRun");

    let result = unsafe {
        FlutterEngineRun(
            FLUTTER_ENGINE_VERSION,
            renderer.as_ptr().cast(),
            project.as_ptr().cast(),
            state.cast(),
            &mut engine,
        )
    };

    if result != 0 || engine.is_null() {
        unsafe { dlclose(app_handle) };
        return Err(format!(
            "FlutterEngineRun failed rc={result} engine={engine:p}"
        ));
    }

    {
        let mut guard = match unsafe { &*state }.app_handle.lock() {
            Ok(guard) => guard,
            Err(poisoned) => poisoned.into_inner(),
        };
        *guard = app_handle as usize;
    }

    {
        let mut guard = match unsafe { &*state }.engine.lock() {
            Ok(guard) => guard,
            Err(poisoned) => poisoned.into_inner(),
        };
        *guard = engine as usize;
    }

    unsafe { &*state }
        .vsync
        .engine
        .store(engine as usize, Ordering::Release);

    log_str("FLUTTER_ENGINE_RUN=PASS renderer=OpenGL");

    unsafe {
        send_metrics(activity, state);
        send_flutter_settings(activity, state);
    }

    let schedule = unsafe { FlutterEngineScheduleFrame(engine) };
    log_str(&format!("FlutterEngineScheduleFrame rc={schedule}"));

    Ok(())
}

pub(super) unsafe fn send_flutter_settings(
    activity: *mut ANativeActivity,
    state: *mut HostState,
) -> bool {
    if activity.is_null() || state.is_null() {
        return false;
    }

    let engine = input_engine(state);

    if engine == 0 {
        return false;
    }

    static CHANNEL: &[u8] = b"flutter/settings\0";

    let (text_scale, use_24_hour, ui_mode) = rodin_android_user_settings(activity);

    const UI_MODE_NIGHT_MASK: i32 = 0x30;
    const UI_MODE_NIGHT_YES: i32 = 0x20;

    let brightness = if (ui_mode & UI_MODE_NIGHT_MASK) == UI_MODE_NIGHT_YES {
        "dark"
    } else {
        "light"
    };

    let payload = format!(
        "{{\"textScaleFactor\":{text_scale:.4},\
\"alwaysUse24HourFormat\":{},\
\"platformBrightness\":\"{brightness}\"}}",
        if use_24_hour { "true" } else { "false" },
    );

    let bytes = payload.as_bytes();
    let mut message = vec![0u8; FLUTTER_PLATFORM_MESSAGE_SIZE];

    put_usize(
        &mut message,
        OFF_PLATFORM_MESSAGE_STRUCT_SIZE,
        FLUTTER_PLATFORM_MESSAGE_SIZE,
    );
    put_usize(
        &mut message,
        OFF_PLATFORM_MESSAGE_CHANNEL,
        CHANNEL.as_ptr() as usize,
    );
    put_usize(
        &mut message,
        OFF_PLATFORM_MESSAGE_MESSAGE,
        bytes.as_ptr() as usize,
    );
    put_usize(&mut message, OFF_PLATFORM_MESSAGE_MESSAGE_SIZE, bytes.len());
    put_usize(&mut message, OFF_PLATFORM_MESSAGE_RESPONSE_HANDLE, 0);

    let rc =
        unsafe { FlutterEngineSendPlatformMessage(engine as *mut c_void, message.as_ptr().cast()) };

    log_str(&format!(
        "FLUTTER_SETTINGS brightness={brightness} \
text_scale={text_scale:.3} use24h={use_24_hour} ui_mode=0x{ui_mode:x} rc={rc}"
    ));

    rc == 0
}

pub(super) unsafe fn send_flutter_lifecycle(state: *mut HostState, lifecycle: &str) -> bool {
    if state.is_null() {
        return false;
    }

    let engine = input_engine(state);
    if engine == 0 {
        return false;
    }

    static CHANNEL: &[u8] = b"flutter/lifecycle\0";
    let payload = format!("AppLifecycleState.{lifecycle}");
    let bytes = payload.as_bytes();
    let mut message = vec![0u8; FLUTTER_PLATFORM_MESSAGE_SIZE];

    put_usize(
        &mut message,
        OFF_PLATFORM_MESSAGE_STRUCT_SIZE,
        FLUTTER_PLATFORM_MESSAGE_SIZE,
    );
    put_usize(
        &mut message,
        OFF_PLATFORM_MESSAGE_CHANNEL,
        CHANNEL.as_ptr() as usize,
    );
    put_usize(
        &mut message,
        OFF_PLATFORM_MESSAGE_MESSAGE,
        bytes.as_ptr() as usize,
    );
    put_usize(&mut message, OFF_PLATFORM_MESSAGE_MESSAGE_SIZE, bytes.len());
    put_usize(&mut message, OFF_PLATFORM_MESSAGE_RESPONSE_HANDLE, 0);

    let rc =
        unsafe { FlutterEngineSendPlatformMessage(engine as *mut c_void, message.as_ptr().cast()) };

    log_str(&format!("FLUTTER_LIFECYCLE={lifecycle} rc={rc}"));
    rc == 0
}
