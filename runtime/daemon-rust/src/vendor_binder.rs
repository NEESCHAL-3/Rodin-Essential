#[cfg(target_os = "android")]
mod implementation {
    use std::ffi::{c_char, c_void};
    use std::ptr;
    use std::sync::OnceLock;

    const STATUS_OK: i32 = 0;
    const FLAG_PRIVATE_VENDOR: u32 = 0x1000_0000;

    #[repr(C)]
    pub struct AIBinder {
        _private: [u8; 0],
    }
    #[repr(C)]
    pub struct AIBinder_Class {
        _private: [u8; 0],
    }
    #[repr(C)]
    pub struct AParcel {
        _private: [u8; 0],
    }
    #[repr(C)]
    pub struct AStatus {
        _private: [u8; 0],
    }

    type OnCreate = unsafe extern "C" fn(*mut c_void) -> *mut c_void;
    type OnDestroy = unsafe extern "C" fn(*mut c_void);
    type OnTransact = unsafe extern "C" fn(*mut AIBinder, u32, *const AParcel, *mut AParcel) -> i32;

    #[link(name = "binder_ndk")]
    unsafe extern "C" {
        fn AIBinder_Class_define(
            descriptor: *const c_char,
            on_create: OnCreate,
            on_destroy: OnDestroy,
            on_transact: OnTransact,
        ) -> *mut AIBinder_Class;
        fn AIBinder_associateClass(binder: *mut AIBinder, clazz: *const AIBinder_Class) -> bool;
        fn AIBinder_prepareTransaction(binder: *mut AIBinder, input: *mut *mut AParcel) -> i32;
        fn AIBinder_transact(
            binder: *mut AIBinder,
            code: u32,
            input: *mut *mut AParcel,
            output: *mut *mut AParcel,
            flags: u32,
        ) -> i32;
        fn AIBinder_decStrong(binder: *mut AIBinder);
        fn AParcel_writeInt32(parcel: *mut AParcel, value: i32) -> i32;
        fn AParcel_readInt32(parcel: *const AParcel, value: *mut i32) -> i32;
        fn AParcel_readStatusHeader(parcel: *const AParcel, status: *mut *mut AStatus) -> i32;
        fn AParcel_delete(parcel: *mut AParcel);
        fn AStatus_isOk(status: *const AStatus) -> bool;
        fn AStatus_delete(status: *mut AStatus);
    }

    unsafe extern "C" fn on_create(_: *mut c_void) -> *mut c_void {
        ptr::null_mut()
    }

    unsafe extern "C" fn on_destroy(_: *mut c_void) {}

    unsafe extern "C" fn on_transact(
        _: *mut AIBinder,
        _: u32,
        _: *const AParcel,
        _: *mut AParcel,
    ) -> i32 {
        -38
    }

    const RTLD_NOW: i32 = 2;

    type CheckServiceFn = unsafe extern "C" fn(instance: *const c_char) -> *mut AIBinder;

    #[link(name = "dl")]
    unsafe extern "C" {
        fn dlopen(filename: *const c_char, flags: i32) -> *mut c_void;
        fn dlsym(handle: *mut c_void, symbol: *const c_char) -> *mut c_void;
    }

    static CHECK_SERVICE_FN: OnceLock<Option<CheckServiceFn>> = OnceLock::new();
    static TOUCH_CLASS: OnceLock<usize> = OnceLock::new();
    static DISPLAY_CLASS: OnceLock<usize> = OnceLock::new();

    fn service_manager_check_service(instance: *const c_char) -> *mut AIBinder {
        let resolved = CHECK_SERVICE_FN.get_or_init(|| unsafe {
            let handle = dlopen(c"libbinder_ndk.so".as_ptr(), RTLD_NOW);
            if handle.is_null() {
                return None;
            }

            let set_threads_sym = dlsym(
                handle,
                c"ABinderProcess_setThreadPoolMaxThreadCount".as_ptr(),
            );
            if !set_threads_sym.is_null() {
                let set_threads: unsafe extern "C" fn(u32) -> bool =
                    std::mem::transmute(set_threads_sym);
                set_threads(4);
            }
            let start_threads_sym = dlsym(handle, c"ABinderProcess_startThreadPool".as_ptr());
            if !start_threads_sym.is_null() {
                let start_threads: unsafe extern "C" fn() = std::mem::transmute(start_threads_sym);
                start_threads();
            }

            let symbol = dlsym(handle, c"AServiceManager_checkService".as_ptr());
            if symbol.is_null() {
                return None;
            }

            Some(std::mem::transmute::<*mut c_void, CheckServiceFn>(symbol))
        });

        match *resolved {
            Some(function) => unsafe { function(instance) },
            None => ptr::null_mut(),
        }
    }

    fn class_for(
        descriptor: &'static [u8],
        slot: &'static OnceLock<usize>,
    ) -> *const AIBinder_Class {
        let raw = *slot.get_or_init(|| unsafe {
            AIBinder_Class_define(
                descriptor.as_ptr().cast(),
                on_create,
                on_destroy,
                on_transact,
            ) as usize
        });
        raw as *const AIBinder_Class
    }

    fn check_service(
        service: &'static [u8],
        descriptor: &'static [u8],
        slot: &'static OnceLock<usize>,
    ) -> Option<*mut AIBinder> {
        let binder = service_manager_check_service(service.as_ptr().cast());
        if binder.is_null() {
            return None;
        }

        let clazz = class_for(descriptor, slot);
        if clazz.is_null() || !unsafe { AIBinder_associateClass(binder, clazz) } {
            unsafe { AIBinder_decStrong(binder) };
            return None;
        }

        Some(binder)
    }

    pub fn touch_available() -> bool {
        const SERVICE: &[u8] = b"vendor.xiaomi.hw.touchfeature.ITouchFeature/default\0";
        const DESCRIPTOR: &[u8] = b"vendor.xiaomi.hw.touchfeature.ITouchFeature\0";
        let Some(binder) = check_service(SERVICE, DESCRIPTOR, &TOUCH_CLASS) else {
            return false;
        };
        unsafe { AIBinder_decStrong(binder) };
        true
    }

    pub fn display_available() -> bool {
        const SERVICE: &[u8] =
            b"vendor.xiaomi.hardware.displayfeature_aidl.IDisplayFeature/default\0";
        const DESCRIPTOR: &[u8] = b"vendor.xiaomi.hardware.displayfeature_aidl.IDisplayFeature\0";
        let Some(binder) = check_service(SERVICE, DESCRIPTOR, &DISPLAY_CLASS) else {
            return false;
        };
        unsafe { AIBinder_decStrong(binder) };
        true
    }

    pub fn set_touch_mode(display_id: i32, mode: i32, value: i32) -> bool {
        const SERVICE: &[u8] = b"vendor.xiaomi.hw.touchfeature.ITouchFeature/default\0";
        const DESCRIPTOR: &[u8] = b"vendor.xiaomi.hw.touchfeature.ITouchFeature\0";
        let Some(binder) = check_service(SERVICE, DESCRIPTOR, &TOUCH_CLASS) else {
            return false;
        };

        let mut input: *mut AParcel = ptr::null_mut();
        let mut output: *mut AParcel = ptr::null_mut();
        let mut ok = unsafe { AIBinder_prepareTransaction(binder, &mut input) } == STATUS_OK;

        if ok {
            ok &= unsafe { AParcel_writeInt32(input, display_id) } == STATUS_OK;
            ok &= unsafe { AParcel_writeInt32(input, mode) } == STATUS_OK;
            ok &= unsafe { AParcel_writeInt32(input, value) } == STATUS_OK;
        }

        if ok {
            ok &= unsafe {
                AIBinder_transact(binder, 9, &mut input, &mut output, FLAG_PRIVATE_VENDOR)
            } == STATUS_OK;
        } else if !input.is_null() {
            unsafe { AParcel_delete(input) };
        }

        if ok && !output.is_null() {
            let mut status: *mut AStatus = ptr::null_mut();
            ok &= unsafe { AParcel_readStatusHeader(output, &mut status) } == STATUS_OK;
            if !status.is_null() {
                ok &= unsafe { AStatus_isOk(status) };
                unsafe { AStatus_delete(status) };
            } else {
                ok = false;
            }

            let mut result = -1i32;
            if ok {
                ok &= unsafe { AParcel_readInt32(output, &mut result) } == STATUS_OK;
                ok &= result == 0;
            }
        } else {
            ok = false;
        }

        if !output.is_null() {
            unsafe { AParcel_delete(output) };
        }
        unsafe { AIBinder_decStrong(binder) };
        ok
    }

    pub fn set_display_feature(case_id: i32, mode_id: i32, cookie: i32) -> bool {
        const SERVICE: &[u8] =
            b"vendor.xiaomi.hardware.displayfeature_aidl.IDisplayFeature/default\0";
        const DESCRIPTOR: &[u8] = b"vendor.xiaomi.hardware.displayfeature_aidl.IDisplayFeature\0";
        let Some(binder) = check_service(SERVICE, DESCRIPTOR, &DISPLAY_CLASS) else {
            return false;
        };

        let mut input: *mut AParcel = ptr::null_mut();
        let mut output: *mut AParcel = ptr::null_mut();
        let mut ok = unsafe { AIBinder_prepareTransaction(binder, &mut input) } == STATUS_OK;

        for value in [0, case_id, mode_id, cookie] {
            if ok {
                ok &= unsafe { AParcel_writeInt32(input, value) } == STATUS_OK;
            }
        }

        if ok {
            ok &= unsafe { AIBinder_transact(binder, 7, &mut input, &mut output, 0) } == STATUS_OK;
        } else if !input.is_null() {
            unsafe { AParcel_delete(input) };
        }

        if ok && !output.is_null() {
            let mut status: *mut AStatus = ptr::null_mut();
            ok &= unsafe { AParcel_readStatusHeader(output, &mut status) } == STATUS_OK;
            if !status.is_null() {
                ok &= unsafe { AStatus_isOk(status) };
                unsafe { AStatus_delete(status) };
            } else {
                ok = false;
            }
        } else {
            ok = false;
        }

        if !output.is_null() {
            unsafe { AParcel_delete(output) };
        }
        unsafe { AIBinder_decStrong(binder) };
        ok
    }
}

#[cfg(not(target_os = "android"))]
mod implementation {
    pub fn touch_available() -> bool {
        false
    }
    pub fn display_available() -> bool {
        false
    }
    pub fn set_touch_mode(_: i32, _: i32, _: i32) -> bool {
        false
    }
    pub fn set_display_feature(_: i32, _: i32, _: i32) -> bool {
        false
    }
}

pub(super) use implementation::*;
