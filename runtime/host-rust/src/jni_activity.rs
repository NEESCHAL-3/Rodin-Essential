use crate::ffi::{
    AChoreographer, AChoreographer_getInstance, AChoreographer_postFrameCallback64, ANativeActivity,
};
use crate::logging::log_str;
use core::ffi::c_void;

// Media permission JNI bridge.
// FFI reads are atomic only; permission UI is requested from the
// NativeActivity/main choreographer thread.

pub(super) static RODIN_PHOTO_ACTIVITY: std::sync::atomic::AtomicUsize =
    std::sync::atomic::AtomicUsize::new(0);
static RODIN_PHOTO_CHOREOGRAPHER: std::sync::atomic::AtomicUsize =
    std::sync::atomic::AtomicUsize::new(0);
static RODIN_PHOTO_PERMISSION_STATE: std::sync::atomic::AtomicI32 =
    std::sync::atomic::AtomicI32::new(0);
static RODIN_PHOTO_REQUEST_PENDING: std::sync::atomic::AtomicBool =
    std::sync::atomic::AtomicBool::new(false);
static RODIN_PHOTO_REQUEST_SCHEDULED: std::sync::atomic::AtomicBool =
    std::sync::atomic::AtomicBool::new(false);

pub(super) fn rodin_photo_vm_and_object(
    activity: *mut ANativeActivity,
) -> Option<(jni::JavaVM, jni::sys::jobject, i32)> {
    if activity.is_null() {
        return None;
    }

    let (vm_raw, object_raw, sdk) = unsafe {
        (
            (*activity).vm as *mut jni::sys::JavaVM,
            (*activity).clazz as jni::sys::jobject,
            (*activity).sdk_version,
        )
    };

    if vm_raw.is_null() || object_raw.is_null() {
        return None;
    }

    let vm = unsafe { jni::JavaVM::from_raw(vm_raw) }.ok()?;
    Some((vm, object_raw, sdk))
}

pub(super) fn rodin_prepare_launch_window(activity: *mut ANativeActivity) {
    let Some((vm, object_raw, _)) = rodin_photo_vm_and_object(activity) else {
        return;
    };

    let mut env = match vm.get_env() {
        Ok(env) => env,
        Err(_) => return,
    };

    let result: jni::errors::Result<bool> = env.with_local_frame(8, |env| {
        let activity_obj = unsafe { jni::objects::JObject::from_raw(object_raw) };

        let window = env
            .call_method(&activity_obj, "getWindow", "()Landroid/view/Window;", &[])?
            .l()?;

        let decor = env
            .call_method(&window, "getDecorView", "()Landroid/view/View;", &[])?
            .l()?;

        env.call_method(
            &decor,
            "setBackgroundColor",
            "(I)V",
            &[jni::objects::JValue::Int(-1)],
        )?;
        env.call_method(&decor, "invalidate", "()V", &[])?;

        env.call_method(
            &activity_obj,
            "setTranslucent",
            "(Z)Z",
            &[jni::objects::JValue::Bool(0)],
        )?
        .z()
    });

    match result {
        Ok(opaque) => log_str(&format!(
            "LAUNCH_WINDOW_PREPARED=PASS background=white opaque={opaque}"
        )),
        Err(error) => {
            let _ = env.exception_clear();
            log_str(&format!("LAUNCH_WINDOW_PREPARED=FAIL error={error}"));
        }
    }
}

fn rodin_photo_check_named(activity: *mut ANativeActivity, permission_name: &str) -> bool {
    let Some((vm, object_raw, _)) = rodin_photo_vm_and_object(activity) else {
        return false;
    };

    let mut env = match vm.get_env() {
        Ok(env) => env,
        Err(_) => return false,
    };

    let result: jni::errors::Result<bool> = env.with_local_frame(8, |env| {
        let activity_obj = unsafe { jni::objects::JObject::from_raw(object_raw) };

        let permission = env.new_string(permission_name)?;
        let permission_obj = jni::objects::JObject::from(permission);

        let grant = env
            .call_method(
                &activity_obj,
                "checkSelfPermission",
                "(Ljava/lang/String;)I",
                &[jni::objects::JValue::Object(&permission_obj)],
            )?
            .i()?;

        Ok(grant == 0)
    });

    match result {
        Ok(value) => value,
        Err(_) => {
            let _ = env.exception_clear();
            false
        }
    }
}

fn rodin_photo_compute_permission_state(activity: *mut ANativeActivity) -> i32 {
    if activity.is_null() {
        return 0;
    }

    let sdk = unsafe { (*activity).sdk_version };

    if sdk >= 33 {
        if rodin_photo_check_named(activity, "android.permission.READ_MEDIA_IMAGES") {
            return 2;
        }

        if sdk >= 34
            && rodin_photo_check_named(
                activity,
                "android.permission.READ_MEDIA_VISUAL_USER_SELECTED",
            )
        {
            return 1;
        }

        0
    } else if rodin_photo_check_named(activity, "android.permission.READ_EXTERNAL_STORAGE") {
        2
    } else {
        0
    }
}

pub(super) fn rodin_photo_refresh_permission(activity: *mut ANativeActivity) {
    let state = rodin_photo_compute_permission_state(activity);

    RODIN_PHOTO_PERMISSION_STATE.store(state, std::sync::atomic::Ordering::Release);
}

fn rodin_photo_request_on_main(activity: *mut ANativeActivity) -> bool {
    let Some((vm, object_raw, sdk)) = rodin_photo_vm_and_object(activity) else {
        return false;
    };

    let mut env = match vm.get_env() {
        Ok(env) => env,
        Err(_) => return false,
    };

    let result: jni::errors::Result<bool> = env.with_local_frame(24, |env| {
        let activity_obj = unsafe { jni::objects::JObject::from_raw(object_raw) };

        let permissions: Vec<&str> = if sdk >= 34 {
            vec![
                "android.permission.READ_MEDIA_IMAGES",
                "android.permission.READ_MEDIA_VISUAL_USER_SELECTED",
            ]
        } else if sdk >= 33 {
            vec!["android.permission.READ_MEDIA_IMAGES"]
        } else {
            vec!["android.permission.READ_EXTERNAL_STORAGE"]
        };

        let string_class = env.find_class("java/lang/String")?;

        let array = env.new_object_array(
            permissions.len() as i32,
            string_class,
            jni::objects::JObject::null(),
        )?;

        for (index, name) in permissions.iter().enumerate() {
            let value = env.new_string(*name)?;
            env.set_object_array_element(&array, index as i32, value)?;
        }

        let array_obj = jni::objects::JObject::from(array);

        env.call_method(
            &activity_obj,
            "requestPermissions",
            "([Ljava/lang/String;I)V",
            &[
                jni::objects::JValue::Object(&array_obj),
                jni::objects::JValue::Int(19019),
            ],
        )?;

        Ok(true)
    });

    match result {
        Ok(value) => value,
        Err(_) => {
            let _ = env.exception_clear();
            false
        }
    }
}

extern "C" fn rodin_photo_frame_callback(_frame_time_nanos: i64, _data: *mut core::ffi::c_void) {
    RODIN_PHOTO_REQUEST_SCHEDULED.store(false, std::sync::atomic::Ordering::Release);

    if !RODIN_PHOTO_REQUEST_PENDING.swap(false, std::sync::atomic::Ordering::AcqRel) {
        return;
    }

    let activity =
        RODIN_PHOTO_ACTIVITY.load(std::sync::atomic::Ordering::Acquire) as *mut ANativeActivity;

    if !activity.is_null() {
        let _ = rodin_photo_request_on_main(activity);
    }
}

fn rodin_photo_schedule_request() -> bool {
    let choreographer = RODIN_PHOTO_CHOREOGRAPHER.load(std::sync::atomic::Ordering::Acquire)
        as *mut core::ffi::c_void;

    if choreographer.is_null() {
        return false;
    }

    RODIN_PHOTO_REQUEST_PENDING.store(true, std::sync::atomic::Ordering::Release);

    if RODIN_PHOTO_REQUEST_SCHEDULED
        .compare_exchange(
            false,
            true,
            std::sync::atomic::Ordering::AcqRel,
            std::sync::atomic::Ordering::Acquire,
        )
        .is_err()
    {
        return true;
    }

    unsafe {
        AChoreographer_postFrameCallback64(
            choreographer as *mut AChoreographer,
            rodin_photo_frame_callback,
            core::ptr::null_mut(),
        );
    }

    true
}

pub(super) fn rodin_photo_init(activity: *mut ANativeActivity) {
    if activity.is_null() {
        return;
    }

    RODIN_PHOTO_ACTIVITY.store(activity as usize, std::sync::atomic::Ordering::Release);

    let choreographer = unsafe { AChoreographer_getInstance() };

    RODIN_PHOTO_CHOREOGRAPHER.store(choreographer as usize, std::sync::atomic::Ordering::Release);

    rodin_photo_refresh_permission(activity);
}

#[unsafe(no_mangle)]
pub extern "C" fn rodin_host_photo_permission_state() -> i32 {
    RODIN_PHOTO_PERMISSION_STATE.load(std::sync::atomic::Ordering::Acquire)
}

#[unsafe(no_mangle)]
pub extern "C" fn rodin_host_request_photo_permission() -> i32 {
    if rodin_photo_schedule_request() { 1 } else { 0 }
}
// Dart only posts a semantic integer. JNI work is deferred to the
// NativeActivity main AChoreographer and never runs on Flutter's UI thread.
static RODIN_HAPTIC_ACTIVITY: std::sync::atomic::AtomicUsize =
    std::sync::atomic::AtomicUsize::new(0);
static RODIN_HAPTIC_CHOREOGRAPHER: std::sync::atomic::AtomicUsize =
    std::sync::atomic::AtomicUsize::new(0);
static RODIN_HAPTIC_PENDING: std::sync::atomic::AtomicI32 = std::sync::atomic::AtomicI32::new(0);
static RODIN_HAPTIC_SCHEDULED: std::sync::atomic::AtomicBool =
    std::sync::atomic::AtomicBool::new(false);

#[link(name = "android")]
unsafe extern "C" {
    #[link_name = "AChoreographer_getInstance"]
    fn rodin_haptic_choreographer_get_instance() -> *mut AChoreographer;

    #[link_name = "AChoreographer_postFrameCallback64"]
    fn rodin_haptic_post_frame_callback64(
        choreographer: *mut AChoreographer,
        callback: unsafe extern "C" fn(i64, *mut c_void),
        data: *mut c_void,
    );
}

fn rodin_haptic_constant(kind: i32, sdk: i32) -> i32 {
    match kind {
        1 => 1, // VIRTUAL_KEY
        2 => 6, // CONTEXT_CLICK
        3 => {
            if sdk >= 34 {
                21
            } else {
                6
            }
        } // TOGGLE_ON
        4 => {
            if sdk >= 34 {
                22
            } else {
                6
            }
        } // TOGGLE_OFF
        5 => {
            if sdk >= 34 {
                26
            } else {
                4
            }
        } // SEGMENT_TICK
        6 => {
            if sdk >= 34 {
                27
            } else {
                4
            }
        } // SEGMENT_FREQUENT_TICK
        7 => {
            if sdk >= 30 {
                16
            } else {
                1
            }
        } // CONFIRM
        8 => {
            if sdk >= 30 {
                17
            } else {
                6
            }
        } // REJECT
        9 => {
            if sdk >= 30 {
                13
            } else {
                8
            }
        } // End gesture.
        _ => 1,
    }
}

fn rodin_haptic_perform_on_main(kind: i32) -> bool {
    let activity_ptr =
        RODIN_HAPTIC_ACTIVITY.load(std::sync::atomic::Ordering::Acquire) as *mut ANativeActivity;

    if activity_ptr.is_null() {
        return false;
    }

    let (vm_raw, activity_raw, sdk) = unsafe {
        (
            (*activity_ptr).vm as *mut jni::sys::JavaVM,
            (*activity_ptr).clazz as jni::sys::jobject,
            (*activity_ptr).sdk_version,
        )
    };

    if vm_raw.is_null() || activity_raw.is_null() {
        return false;
    }

    let vm = match unsafe { jni::JavaVM::from_raw(vm_raw) } {
        Ok(vm) => vm,
        Err(_) => return false,
    };

    let mut env = match vm.get_env() {
        Ok(env) => env,
        Err(_) => return false,
    };

    let constant = rodin_haptic_constant(kind, sdk);

    let result: jni::errors::Result<bool> = env.with_local_frame(8, |env| {
        let activity = unsafe { jni::objects::JObject::from_raw(activity_raw) };

        let window = env
            .call_method(&activity, "getWindow", "()Landroid/view/Window;", &[])?
            .l()?;

        let decor = env
            .call_method(&window, "getDecorView", "()Landroid/view/View;", &[])?
            .l()?;

        env.call_method(
            &decor,
            "performHapticFeedback",
            "(I)Z",
            &[jni::objects::JValue::Int(constant)],
        )?
        .z()
    });

    match result {
        Ok(accepted) => accepted,
        Err(_) => {
            let _ = env.exception_clear();
            false
        }
    }
}

extern "C" fn rodin_haptic_frame_callback(_frame_time_nanos: i64, _data: *mut core::ffi::c_void) {
    RODIN_HAPTIC_SCHEDULED.store(false, std::sync::atomic::Ordering::Release);

    let kind = RODIN_HAPTIC_PENDING.swap(0, std::sync::atomic::Ordering::AcqRel);

    if kind != 0 {
        let _ = rodin_haptic_perform_on_main(kind);
    }

    if RODIN_HAPTIC_PENDING.load(std::sync::atomic::Ordering::Acquire) != 0 {
        let _ = rodin_host_haptic_schedule();
    }
}

fn rodin_host_haptic_schedule() -> bool {
    let choreographer = RODIN_HAPTIC_CHOREOGRAPHER.load(std::sync::atomic::Ordering::Acquire)
        as *mut core::ffi::c_void;

    if choreographer.is_null() {
        return false;
    }

    if RODIN_HAPTIC_SCHEDULED
        .compare_exchange(
            false,
            true,
            std::sync::atomic::Ordering::AcqRel,
            std::sync::atomic::Ordering::Acquire,
        )
        .is_err()
    {
        return true;
    }

    unsafe {
        rodin_haptic_post_frame_callback64(
            choreographer as *mut AChoreographer,
            rodin_haptic_frame_callback,
            core::ptr::null_mut(),
        );
    }

    true
}

pub(super) fn rodin_haptic_init(activity: *mut ANativeActivity) {
    if activity.is_null() {
        return;
    }

    RODIN_HAPTIC_ACTIVITY.store(activity as usize, std::sync::atomic::Ordering::Release);

    let choreographer = unsafe { rodin_haptic_choreographer_get_instance() };
    RODIN_HAPTIC_CHOREOGRAPHER.store(choreographer as usize, std::sync::atomic::Ordering::Release);
}

#[unsafe(no_mangle)]
pub extern "C" fn rodin_host_haptic(kind: i32) -> i32 {
    if !(1..=9).contains(&kind) {
        return 0;
    }

    if RODIN_HAPTIC_ACTIVITY.load(std::sync::atomic::Ordering::Acquire) == 0 {
        return 0;
    }

    // Coalesce bursts to one semantic feedback request per Android frame.
    RODIN_HAPTIC_PENDING.store(kind, std::sync::atomic::Ordering::Release);
    if rodin_host_haptic_schedule() { 1 } else { 0 }
}

#[unsafe(no_mangle)]
pub extern "C" fn rodin_host_haptic_ready() -> i32 {
    if RODIN_HAPTIC_ACTIVITY.load(std::sync::atomic::Ordering::Acquire) != 0
        && RODIN_HAPTIC_CHOREOGRAPHER.load(std::sync::atomic::Ordering::Acquire) != 0
    {
        1
    } else {
        0
    }
}

pub fn rodin_host_open_url_jni(code: i32) -> bool {
    let url = match code {
        0 => "https://github.com/NEESCHAL-3",
        1 => "https://t.me/PocoX7ProNepalChat",
        2 => "https://github.com/EricDark231",
        3 => "https://t.me/EricDark231",
        _ => return false,
    };

    let activity_ptr =
        RODIN_HAPTIC_ACTIVITY.load(std::sync::atomic::Ordering::Acquire) as *mut ANativeActivity;

    if activity_ptr.is_null() {
        eprintln!("RODIN_OPEN_URL activity_ptr is null");
        return false;
    }

    let (vm_raw, activity_raw) = unsafe {
        (
            (*activity_ptr).vm as *mut jni::sys::JavaVM,
            (*activity_ptr).clazz as jni::sys::jobject,
        )
    };

    if vm_raw.is_null() || activity_raw.is_null() {
        eprintln!("RODIN_OPEN_URL vm or activity is null");
        return false;
    }

    let vm = match unsafe { jni::JavaVM::from_raw(vm_raw) } {
        Ok(vm) => vm,
        Err(e) => {
            eprintln!("RODIN_OPEN_URL JavaVM::from_raw error {e:?}");
            return false;
        }
    };

    let mut env = match vm.attach_current_thread() {
        Ok(env) => env,
        Err(e) => {
            eprintln!("RODIN_OPEN_URL attach_current_thread error {e:?}");
            return false;
        }
    };

    let result: jni::errors::Result<bool> = env.with_local_frame(16, |env| {
        let activity = unsafe { jni::objects::JObject::from_raw(activity_raw) };
        let url_jstring = env.new_string(url)?;

        let uri_class = env.find_class("android/net/Uri")?;
        let uri = env
            .call_static_method(
                &uri_class,
                "parse",
                "(Ljava/lang/String;)Landroid/net/Uri;",
                &[(&url_jstring).into()],
            )?
            .l()?;

        let action_view = env.new_string("android.intent.action.VIEW")?;
        let intent_class = env.find_class("android/content/Intent")?;
        let intent = env.new_object(
            &intent_class,
            "(Ljava/lang/String;Landroid/net/Uri;)V",
            &[(&action_view).into(), (&uri).into()],
        )?;

        let _ = env.call_method(
            &intent,
            "addFlags",
            "(I)Landroid/content/Intent;",
            &[jni::objects::JValue::Int(0x10000000)],
        );

        env.call_method(
            &activity,
            "startActivity",
            "(Landroid/content/Intent;)V",
            &[(&intent).into()],
        )?;

        Ok(true)
    });

    match result {
        Ok(true) => {
            eprintln!("RODIN_OPEN_URL launched {url}");
            true
        }
        Ok(false) => false,
        Err(e) => {
            eprintln!("RODIN_OPEN_URL JNI error {e:?}");
            false
        }
    }
}

pub(super) fn rodin_android_user_settings(activity: *mut ANativeActivity) -> (f64, bool, i32) {
    let Some((vm, object_raw, _)) = rodin_photo_vm_and_object(activity) else {
        return (1.0, false, 0);
    };

    let mut env = match vm.get_env() {
        Ok(env) => env,
        Err(_) => return (1.0, false, 0),
    };

    let result: jni::errors::Result<(f64, bool, i32)> = env.with_local_frame(16, |env| {
        let activity_obj = unsafe { jni::objects::JObject::from_raw(object_raw) };

        let resources = env
            .call_method(
                &activity_obj,
                "getResources",
                "()Landroid/content/res/Resources;",
                &[],
            )?
            .l()?;

        let configuration = env
            .call_method(
                &resources,
                "getConfiguration",
                "()Landroid/content/res/Configuration;",
                &[],
            )?
            .l()?;

        let font_scale = env.get_field(&configuration, "fontScale", "F")?.f()? as f64;

        let ui_mode = env.get_field(&configuration, "uiMode", "I")?.i()?;

        let date_format = env.find_class("android/text/format/DateFormat")?;

        let use_24_hour = env
            .call_static_method(
                date_format,
                "is24HourFormat",
                "(Landroid/content/Context;)Z",
                &[jni::objects::JValue::Object(&activity_obj)],
            )?
            .z()?;

        Ok((
            if font_scale.is_finite() && font_scale > 0.0 {
                font_scale
            } else {
                1.0
            },
            use_24_hour,
            ui_mode,
        ))
    });

    match result {
        Ok(value) => value,
        Err(_) => {
            let _ = env.exception_clear();
            (1.0, false, 0)
        }
    }
}
