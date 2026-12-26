use crate::ffi::{__android_log_write, dlerror};
use core::ffi::{c_char, c_int};
use std::ffi::{CStr, CString};

const ANDROID_LOG_INFO: c_int = 4;

pub(super) fn log_str(message: &str) {
    static TAG: &[u8] = b"RodinEssential\0";

    let clean = message.replace('\0', " ");
    if let Ok(text) = CString::new(clean) {
        unsafe {
            __android_log_write(ANDROID_LOG_INFO, TAG.as_ptr().cast(), text.as_ptr());
        }
    }
}

pub(super) fn c_string(pointer: *const c_char) -> String {
    if pointer.is_null() {
        return String::new();
    }

    unsafe { CStr::from_ptr(pointer).to_string_lossy().into_owned() }
}

pub(super) fn dl_error_string() -> String {
    unsafe {
        let error = dlerror();
        if error.is_null() {
            "unknown dlopen/dlsym error".to_string()
        } else {
            CStr::from_ptr(error).to_string_lossy().into_owned()
        }
    }
}
