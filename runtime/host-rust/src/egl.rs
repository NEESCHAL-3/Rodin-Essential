use crate::activity::HostState;
use crate::ffi::{
    ANativeWindow, ANativeWindow_getHeight, ANativeWindow_getWidth,
    ANativeWindow_setBuffersGeometry, eglBindAPI, eglChooseConfig, eglCreateContext,
    eglCreatePbufferSurface, eglCreateWindowSurface, eglDestroyContext, eglDestroySurface,
    eglGetConfigAttrib, eglGetDisplay, eglGetError, eglGetProcAddress, eglInitialize,
    eglMakeCurrent, eglSwapBuffers, eglSwapInterval, eglTerminate, glClear, glClearColor,
    glViewport,
};
use crate::logging::log_str;
use core::ffi::{c_char, c_int, c_void};
use core::ptr;
use std::sync::atomic::Ordering;

pub(super) const WINDOW_FORMAT_RGBA_8888: c_int = 1;

const EGL_FALSE: c_int = 0;
const EGL_NONE: c_int = 0x3038;
const EGL_SURFACE_TYPE: c_int = 0x3033;
const EGL_WINDOW_BIT: c_int = 0x0004;
const EGL_PBUFFER_BIT: c_int = 0x0001;
const EGL_RENDERABLE_TYPE: c_int = 0x3040;
const EGL_OPENGL_ES3_BIT: c_int = 0x0040;
const EGL_RED_SIZE: c_int = 0x3024;
const EGL_GREEN_SIZE: c_int = 0x3023;
const EGL_BLUE_SIZE: c_int = 0x3022;
const EGL_ALPHA_SIZE: c_int = 0x3021;
const EGL_CONTEXT_CLIENT_VERSION: c_int = 0x3098;
const EGL_NATIVE_VISUAL_ID: c_int = 0x302E;
const EGL_WIDTH: c_int = 0x3057;
const EGL_HEIGHT: c_int = 0x3056;
const EGL_OPENGL_ES_API: u32 = 0x30A0;

#[derive(Default)]
pub(super) struct EglState {
    display: usize,
    config: usize,
    surface: usize,
    context: usize,
    resource_surface: usize,
    raster_fallback_surface: usize,
    resource_context: usize,
    retired_surfaces: Vec<usize>,
    surface_generation: u64,
    bound_generation: u64,
    presented_generation: u64,
}

fn egl_error_hex() -> String {
    unsafe { format!("0x{:04x}", eglGetError()) }
}

pub(super) unsafe fn init_egl(
    state: *mut HostState,
    window: *mut ANativeWindow,
) -> Result<(), String> {
    if state.is_null() || window.is_null() {
        return Err("init_egl null state/window".to_string());
    }

    let host = unsafe { &*state };
    let mut egl = match host.egl.lock() {
        Ok(guard) => guard,
        Err(poisoned) => poisoned.into_inner(),
    };

    if egl.display == 0 {
        let display = unsafe { eglGetDisplay(ptr::null_mut()) };
        if display.is_null() {
            return Err(format!("eglGetDisplay failed {}", egl_error_hex()));
        }

        let mut major = 0;
        let mut minor = 0;
        if unsafe { eglInitialize(display, &mut major, &mut minor) } == EGL_FALSE {
            return Err(format!("eglInitialize failed {}", egl_error_hex()));
        }

        if unsafe { eglBindAPI(EGL_OPENGL_ES_API) } == EGL_FALSE {
            unsafe { eglTerminate(display) };
            return Err(format!("eglBindAPI failed {}", egl_error_hex()));
        }

        let config_attribs = [
            EGL_SURFACE_TYPE,
            EGL_WINDOW_BIT | EGL_PBUFFER_BIT,
            EGL_RENDERABLE_TYPE,
            EGL_OPENGL_ES3_BIT,
            EGL_RED_SIZE,
            8,
            EGL_GREEN_SIZE,
            8,
            EGL_BLUE_SIZE,
            8,
            EGL_ALPHA_SIZE,
            8,
            EGL_NONE,
        ];

        let mut config: *mut c_void = ptr::null_mut();
        let mut config_count = 0;
        if unsafe {
            eglChooseConfig(
                display,
                config_attribs.as_ptr(),
                &mut config,
                1,
                &mut config_count,
            )
        } == EGL_FALSE
            || config_count < 1
            || config.is_null()
        {
            unsafe { eglTerminate(display) };
            return Err(format!("eglChooseConfig failed {}", egl_error_hex()));
        }

        let context_attribs = [EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE];
        let context =
            unsafe { eglCreateContext(display, config, ptr::null_mut(), context_attribs.as_ptr()) };
        if context.is_null() {
            unsafe { eglTerminate(display) };
            return Err(format!("eglCreateContext failed {}", egl_error_hex()));
        }

        let resource_context =
            unsafe { eglCreateContext(display, config, context, context_attribs.as_ptr()) };
        if resource_context.is_null() {
            unsafe {
                eglDestroyContext(display, context);
                eglTerminate(display);
            }
            return Err(format!(
                "eglCreateContext(resource) failed {}",
                egl_error_hex()
            ));
        }

        let pbuffer_attribs = [EGL_WIDTH, 1, EGL_HEIGHT, 1, EGL_NONE];
        let resource_surface =
            unsafe { eglCreatePbufferSurface(display, config, pbuffer_attribs.as_ptr()) };
        if resource_surface.is_null() {
            unsafe {
                eglDestroyContext(display, resource_context);
                eglDestroyContext(display, context);
                eglTerminate(display);
            }
            return Err(format!(
                "eglCreatePbufferSurface failed {}",
                egl_error_hex()
            ));
        }

        // The raster and upload contexts run on different threads, so they must
        // never share one current pbuffer. Keep the raster context usable when
        // Android temporarily removes its window (Home/Recents/predictive exit).
        let raster_fallback =
            unsafe { eglCreatePbufferSurface(display, config, pbuffer_attribs.as_ptr()) };
        if raster_fallback.is_null() {
            unsafe {
                eglDestroySurface(display, resource_surface);
                eglDestroyContext(display, resource_context);
                eglDestroyContext(display, context);
                eglTerminate(display);
            }
            return Err(format!(
                "eglCreatePbufferSurface(raster) failed {}",
                egl_error_hex()
            ));
        }

        egl.display = display as usize;
        egl.config = config as usize;
        egl.context = context as usize;
        egl.resource_context = resource_context as usize;
        egl.resource_surface = resource_surface as usize;
        egl.raster_fallback_surface = raster_fallback as usize;

        log_str(&format!("EGL_CONTEXTS=PASS version={major}.{minor}"));
    }

    if egl.surface != 0 {
        return Ok(());
    }

    let display = egl.display as *mut c_void;
    let config = egl.config as *mut c_void;

    let mut visual_id = 0;
    if unsafe { eglGetConfigAttrib(display, config, EGL_NATIVE_VISUAL_ID, &mut visual_id) }
        != EGL_FALSE
        && visual_id != 0
    {
        unsafe {
            ANativeWindow_setBuffersGeometry(window, 0, 0, visual_id);
        }
    }

    let surface_attribs = [EGL_NONE];
    let surface =
        unsafe { eglCreateWindowSurface(display, config, window.cast(), surface_attribs.as_ptr()) };

    if surface.is_null() {
        return Err(format!("eglCreateWindowSurface failed {}", egl_error_hex()));
    }

    // The onscreen context belongs to Flutter's raster thread after startup.
    // Never bind it here on the NativeActivity/platform thread. Rebinding is
    // deferred to the embedder make_current callback on the raster thread.
    egl.surface = surface as usize;
    egl.surface_generation = egl.surface_generation.wrapping_add(1);
    if egl.surface_generation == 0 {
        egl.surface_generation = 1;
    }
    let generation = egl.surface_generation;

    log_str(&format!(
        "EGL_INIT=PASS visual_id={visual_id} renderer=OpenGL_ES3 binding=deferred_raster generation={generation}"
    ));
    log_str(&format!("EGL_SURFACE_READY=PASS generation={generation}"));

    Ok(())
}

pub(super) unsafe fn retire_egl_surface(state: *mut HostState) {
    if state.is_null() {
        return;
    }

    let host = unsafe { &*state };
    let mut egl = match host.egl.lock() {
        Ok(guard) => guard,
        Err(poisoned) => poisoned.into_inner(),
    };

    if egl.surface != 0 {
        let retired = egl.surface;
        egl.surface = 0;
        egl.retired_surfaces.push(retired);
        log_str(&format!(
            "EGL_WINDOW_SURFACE=RETIRED generation={} pending={} ",
            egl.surface_generation,
            egl.retired_surfaces.len(),
        ));
    }
}

pub(super) unsafe fn present_launch_background(state: *mut HostState, window: *mut ANativeWindow) {
    const GL_COLOR_BUFFER_BIT: u32 = 0x0000_4000;

    if state.is_null() || window.is_null() {
        return;
    }

    let host = unsafe { &*state };
    let egl = match host.egl.lock() {
        Ok(guard) => guard,
        Err(poisoned) => poisoned.into_inner(),
    };

    if egl.display == 0 || egl.surface == 0 || egl.context == 0 {
        log_str("LAUNCH_BACKGROUND=FAIL stage=egl_not_ready");
        return;
    }

    let display = egl.display as *mut c_void;
    let surface = egl.surface as *mut c_void;
    let context = egl.context as *mut c_void;
    let width = unsafe { ANativeWindow_getWidth(window) };
    let height = unsafe { ANativeWindow_getHeight(window) };

    if width <= 0 || height <= 0 {
        log_str("LAUNCH_BACKGROUND=FAIL stage=invalid_size");
        return;
    }

    if unsafe { eglMakeCurrent(display, surface, surface, context) } == EGL_FALSE {
        log_str(&format!(
            "LAUNCH_BACKGROUND=FAIL stage=make_current error={}",
            egl_error_hex()
        ));
        return;
    }

    unsafe {
        glViewport(0, 0, width, height);
        glClearColor(1.0, 1.0, 1.0, 1.0);
        glClear(GL_COLOR_BUFFER_BIT);
    }

    let presented = unsafe { eglSwapBuffers(display, surface) } != EGL_FALSE;
    let cleared =
        unsafe { eglMakeCurrent(display, ptr::null_mut(), ptr::null_mut(), ptr::null_mut()) }
            != EGL_FALSE;

    if presented && cleared {
        log_str("LAUNCH_BACKGROUND=PASS renderer=EGL color=white");
    } else {
        log_str(&format!(
            "LAUNCH_BACKGROUND=FAIL stage=present presented={presented} cleared={cleared} error={}",
            egl_error_hex()
        ));
    }
}

pub(super) unsafe fn destroy_egl_all(state: *mut HostState) {
    if state.is_null() {
        return;
    }

    let host = unsafe { &*state };
    let mut egl = match host.egl.lock() {
        Ok(guard) => guard,
        Err(poisoned) => poisoned.into_inner(),
    };

    if egl.display == 0 {
        return;
    }

    let display = egl.display as *mut c_void;

    unsafe {
        // FlutterEngineShutdown has already completed before this full teardown,
        // so no raster thread can still own the render context here.
        eglMakeCurrent(display, ptr::null_mut(), ptr::null_mut(), ptr::null_mut());

        if egl.surface != 0 {
            eglDestroySurface(display, egl.surface as *mut c_void);
        }
        for surface in egl.retired_surfaces.drain(..) {
            if surface != 0 {
                eglDestroySurface(display, surface as *mut c_void);
            }
        }
        if egl.resource_surface != 0 {
            eglDestroySurface(display, egl.resource_surface as *mut c_void);
        }
        if egl.raster_fallback_surface != 0 {
            eglDestroySurface(display, egl.raster_fallback_surface as *mut c_void);
        }
        if egl.resource_context != 0 {
            eglDestroyContext(display, egl.resource_context as *mut c_void);
        }
        if egl.context != 0 {
            eglDestroyContext(display, egl.context as *mut c_void);
        }
        eglTerminate(display);
    }

    *egl = EglState::default();
    log_str("EGL_SHUTDOWN=PASS");
}

pub(super) unsafe extern "C" fn egl_make_current(user_data: *mut c_void) -> bool {
    if user_data.is_null() {
        return false;
    }

    let host = unsafe { &*(user_data.cast::<HostState>()) };
    let mut egl = match host.egl.lock() {
        Ok(guard) => guard,
        Err(poisoned) => poisoned.into_inner(),
    };

    if egl.display == 0 || egl.context == 0 {
        return false;
    }

    let display = egl.display as *mut c_void;

    if egl.surface == 0 {
        // This callback runs on Flutter's raster thread. If the old onscreen
        // context is still current here, detach it on its owning thread before
        // reclaiming retired window surfaces.
        let cleared = unsafe {
            let fallback = egl.raster_fallback_surface as *mut c_void;
            eglMakeCurrent(display, fallback, fallback, egl.context as *mut c_void) != EGL_FALSE
        };

        if cleared && !egl.retired_surfaces.is_empty() {
            let retired_count = egl.retired_surfaces.len();
            for surface in egl.retired_surfaces.drain(..) {
                if surface != 0 {
                    unsafe { eglDestroySurface(display, surface as *mut c_void) };
                }
            }
            log_str(&format!("EGL_RASTER_DETACH=PASS retired={retired_count}"));
        }

        return cleared;
    }

    let surface = egl.surface as *mut c_void;
    let context = egl.context as *mut c_void;

    if unsafe { eglMakeCurrent(display, surface, surface, context) } == EGL_FALSE {
        log_str(&format!(
            "EGL_RASTER_REBIND=FAIL generation={} error={}",
            egl.surface_generation,
            egl_error_hex(),
        ));
        return false;
    }

    unsafe {
        eglSwapInterval(display, 1);
    }

    let retired_count = egl.retired_surfaces.len();
    for retired in egl.retired_surfaces.drain(..) {
        if retired != 0 && retired != surface as usize {
            unsafe { eglDestroySurface(display, retired as *mut c_void) };
        }
    }

    let generation = egl.surface_generation;
    if egl.bound_generation != generation {
        egl.bound_generation = generation;
        log_str(&format!(
            "EGL_RASTER_REBIND=PASS generation={generation} retired={retired_count}"
        ));
    }

    true
}

pub(super) unsafe extern "C" fn egl_clear_current(user_data: *mut c_void) -> bool {
    if user_data.is_null() {
        return false;
    }

    let host = unsafe { &*(user_data.cast::<HostState>()) };
    let egl = match host.egl.lock() {
        Ok(guard) => guard,
        Err(poisoned) => poisoned.into_inner(),
    };

    if egl.display == 0 {
        return false;
    }

    unsafe {
        eglMakeCurrent(
            egl.display as *mut c_void,
            ptr::null_mut(),
            ptr::null_mut(),
            ptr::null_mut(),
        ) != EGL_FALSE
    }
}

pub(super) unsafe extern "C" fn egl_present(user_data: *mut c_void) -> bool {
    if user_data.is_null() {
        return false;
    }

    let host = unsafe { &*(user_data.cast::<HostState>()) };
    let mut egl = match host.egl.lock() {
        Ok(guard) => guard,
        Err(poisoned) => poisoned.into_inner(),
    };

    if egl.display == 0 || egl.surface == 0 {
        return false;
    }

    let ok = unsafe {
        eglSwapBuffers(egl.display as *mut c_void, egl.surface as *mut c_void) != EGL_FALSE
    };

    if ok {
        let generation = egl.surface_generation;
        if egl.presented_generation != generation {
            egl.presented_generation = generation;
            log_str(&format!("EGL_PRESENT=PASS generation={generation}"));
        }
    }

    if ok && !host.first_frame_logged.swap(true, Ordering::AcqRel) {
        log_str("GPU_FIRST_FRAME=PASS backend=EGL/OpenGL/Skia");
        log_str("FLUTTER_FIRST_FRAME=PASS renderer=Skia/OpenGL");
    }

    if !ok {
        log_str(&format!("eglSwapBuffers failed {}", egl_error_hex()));
    }

    ok
}

pub(super) unsafe extern "C" fn egl_fbo(_user_data: *mut c_void) -> u32 {
    0
}

pub(super) unsafe extern "C" fn egl_make_resource_current(user_data: *mut c_void) -> bool {
    if user_data.is_null() {
        return false;
    }

    let host = unsafe { &*(user_data.cast::<HostState>()) };
    let egl = match host.egl.lock() {
        Ok(guard) => guard,
        Err(poisoned) => poisoned.into_inner(),
    };

    if egl.display == 0 || egl.resource_surface == 0 || egl.resource_context == 0 {
        return false;
    }

    unsafe {
        eglMakeCurrent(
            egl.display as *mut c_void,
            egl.resource_surface as *mut c_void,
            egl.resource_surface as *mut c_void,
            egl.resource_context as *mut c_void,
        ) != EGL_FALSE
    }
}

pub(super) unsafe extern "C" fn egl_proc_resolver(
    _user_data: *mut c_void,
    name: *const c_char,
) -> *const c_void {
    if name.is_null() {
        ptr::null()
    } else {
        unsafe { eglGetProcAddress(name) }
    }
}

pub(super) fn has_egl_surface(state: *mut HostState) -> bool {
    if state.is_null() {
        return false;
    }

    let egl = match unsafe { &*state }.egl.lock() {
        Ok(guard) => guard,
        Err(poisoned) => poisoned.into_inner(),
    };
    egl.surface != 0
}
