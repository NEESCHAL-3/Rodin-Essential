use crate::ffi::AInputEvent;
use crate::platform_bridge;

pub(super) static RODIN_BACK_INTERCEPT: std::sync::atomic::AtomicBool =
    std::sync::atomic::AtomicBool::new(false);
pub(super) static RODIN_BACK_PENDING: std::sync::atomic::AtomicBool =
    std::sync::atomic::AtomicBool::new(false);

#[link(name = "android")]
unsafe extern "C" {
    #[link_name = "AInputEvent_getType"]
    fn rodin_input_event_get_type(event: *const AInputEvent) -> i32;

    #[link_name = "AKeyEvent_getAction"]
    fn rodin_key_event_get_action(event: *const AInputEvent) -> i32;

    #[link_name = "AKeyEvent_getKeyCode"]
    fn rodin_key_event_get_key_code(event: *const AInputEvent) -> i32;
}

#[unsafe(no_mangle)]
pub extern "C" fn rodin_host_set_back_intercept(enabled: i32) -> i32 {
    let value = enabled != 0;
    let previous = RODIN_BACK_INTERCEPT.swap(value, std::sync::atomic::Ordering::AcqRel);
    if previous != value {
        platform_bridge::refresh_back();
    }

    if !value {
        RODIN_BACK_PENDING.store(false, std::sync::atomic::Ordering::Release);
    }

    1
}

#[unsafe(no_mangle)]
pub extern "C" fn rodin_host_consume_back_request() -> i32 {
    if RODIN_BACK_PENDING.swap(false, std::sync::atomic::Ordering::AcqRel) {
        1
    } else {
        0
    }
}

pub(super) fn rodin_back_finish_handled(
    event: *const core::ffi::c_void,
    original_handled: i32,
) -> i32 {
    if event.is_null() || !RODIN_BACK_INTERCEPT.load(std::sync::atomic::Ordering::Acquire) {
        return original_handled;
    }

    const AINPUT_EVENT_TYPE_KEY: i32 = 1;
    const AKEYCODE_BACK: i32 = 4;
    const AKEY_EVENT_ACTION_UP: i32 = 1;

    let event_type = unsafe { rodin_input_event_get_type(event as *const AInputEvent) };
    if event_type != AINPUT_EVENT_TYPE_KEY {
        return original_handled;
    }

    let key_code = unsafe { rodin_key_event_get_key_code(event as *const AInputEvent) };
    if key_code != AKEYCODE_BACK {
        return original_handled;
    }

    let action = unsafe { rodin_key_event_get_action(event as *const AInputEvent) };
    if action == AKEY_EVENT_ACTION_UP {
        RODIN_BACK_PENDING.store(true, std::sync::atomic::Ordering::Release);
    }

    // Consume DOWN + UP only while Rodin has an internal page to go back to.
    1
}
