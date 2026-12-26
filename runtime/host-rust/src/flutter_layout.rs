//! Native Flutter embedder structure offsets and buffer writers.

use core::ptr;

pub const FLUTTER_RENDERER_CONFIG_SIZE: usize = 120;
pub const OFF_RENDERER_TYPE: usize = 0;
pub const OFF_RENDERER_OPENGL: usize = 8;
pub const FLUTTER_OPENGL_RENDERER_CONFIG_SIZE: usize = 104;
pub const OFF_OPENGL_STRUCT_SIZE: usize = 0;
pub const OFF_OPENGL_MAKE_CURRENT: usize = 8;
pub const OFF_OPENGL_CLEAR_CURRENT: usize = 16;
pub const OFF_OPENGL_PRESENT: usize = 24;
pub const OFF_OPENGL_FBO: usize = 32;
pub const OFF_OPENGL_MAKE_RESOURCE_CURRENT: usize = 40;
pub const OFF_OPENGL_FBO_RESET_AFTER_PRESENT: usize = 48;
pub const OFF_OPENGL_GL_PROC_RESOLVER: usize = 64;
pub const FLUTTER_PROJECT_ARGS_SIZE: usize = 320;
pub const OFF_PROJECT_STRUCT_SIZE: usize = 0;
pub const OFF_PROJECT_ASSETS_PATH: usize = 8;
pub const OFF_PROJECT_ICU_DATA_PATH: usize = 32;
pub const OFF_PROJECT_COMMAND_LINE_ARGC: usize = 40;
pub const OFF_PROJECT_COMMAND_LINE_ARGV: usize = 48;
pub const OFF_PROJECT_VM_DATA: usize = 64;
pub const OFF_PROJECT_VM_DATA_SIZE: usize = 72;
pub const OFF_PROJECT_VM_INSTRUCTIONS: usize = 80;
pub const OFF_PROJECT_VM_INSTRUCTIONS_SIZE: usize = 88;
pub const OFF_PROJECT_ISOLATE_DATA: usize = 96;
pub const OFF_PROJECT_ISOLATE_DATA_SIZE: usize = 104;
pub const OFF_PROJECT_ISOLATE_INSTRUCTIONS: usize = 112;
pub const OFF_PROJECT_ISOLATE_INSTRUCTIONS_SIZE: usize = 120;
pub const OFF_PROJECT_PERSISTENT_CACHE_PATH: usize = 152;
pub const OFF_PROJECT_SHUTDOWN_VM: usize = 192;
pub const OFF_PROJECT_LOG_CALLBACK: usize = 248;
pub const OFF_PROJECT_LOG_TAG: usize = 256;
pub const OFF_PROJECT_ENABLE_WIDE_GAMUT: usize = 312;
pub const OFF_PROJECT_VSYNC_CALLBACK: usize = 168;
pub const FLUTTER_WINDOW_METRICS_SIZE: usize = 136;
pub const OFF_METRICS_STRUCT_SIZE: usize = 0;
pub const OFF_METRICS_WIDTH: usize = 8;
pub const OFF_METRICS_HEIGHT: usize = 16;
pub const OFF_METRICS_PIXEL_RATIO: usize = 24;
pub const OFF_METRICS_DISPLAY_ID: usize = 80;
pub const OFF_METRICS_VIEW_ID: usize = 88;
pub const OFF_METRICS_HAS_CONSTRAINTS: usize = 96;
pub const FLUTTER_POINTER_EVENT_SIZE: usize = 144;
pub const OFF_POINTER_STRUCT_SIZE: usize = 0;
pub const OFF_POINTER_PHASE: usize = 8;
pub const OFF_POINTER_TIMESTAMP: usize = 16;
pub const OFF_POINTER_X: usize = 24;
pub const OFF_POINTER_Y: usize = 32;
pub const OFF_POINTER_DEVICE: usize = 40;
pub const OFF_POINTER_SIGNAL_KIND: usize = 44;
pub const OFF_POINTER_SCROLL_X: usize = 48;
pub const OFF_POINTER_SCROLL_Y: usize = 56;
pub const OFF_POINTER_DEVICE_KIND: usize = 64;
pub const OFF_POINTER_BUTTONS: usize = 72;
pub const OFF_POINTER_VIEW_ID: usize = 112;
pub const OFF_POINTER_PRESSURE: usize = 120;
pub const OFF_POINTER_PRESSURE_MIN: usize = 128;
pub const OFF_POINTER_PRESSURE_MAX: usize = 136;
pub const FLUTTER_PLATFORM_MESSAGE_SIZE: usize = 40;
pub const OFF_PLATFORM_MESSAGE_STRUCT_SIZE: usize = 0;
pub const OFF_PLATFORM_MESSAGE_CHANNEL: usize = 8;
pub const OFF_PLATFORM_MESSAGE_MESSAGE: usize = 16;
pub const OFF_PLATFORM_MESSAGE_MESSAGE_SIZE: usize = 24;
pub const OFF_PLATFORM_MESSAGE_RESPONSE_HANDLE: usize = 32;

pub(super) fn put_usize(buffer: &mut [u8], offset: usize, value: usize) {
    if offset + core::mem::size_of::<usize>() <= buffer.len() {
        unsafe {
            ptr::write_unaligned(buffer.as_mut_ptr().add(offset).cast::<usize>(), value);
        }
    }
}

pub(super) fn put_i32(buffer: &mut [u8], offset: usize, value: i32) {
    if offset + core::mem::size_of::<i32>() <= buffer.len() {
        unsafe {
            ptr::write_unaligned(buffer.as_mut_ptr().add(offset).cast::<i32>(), value);
        }
    }
}

pub(super) fn put_u64(buffer: &mut [u8], offset: usize, value: u64) {
    if offset + core::mem::size_of::<u64>() <= buffer.len() {
        unsafe {
            ptr::write_unaligned(buffer.as_mut_ptr().add(offset).cast::<u64>(), value);
        }
    }
}

pub(super) fn put_i64(buffer: &mut [u8], offset: usize, value: i64) {
    if offset + core::mem::size_of::<i64>() <= buffer.len() {
        unsafe {
            ptr::write_unaligned(buffer.as_mut_ptr().add(offset).cast::<i64>(), value);
        }
    }
}

pub(super) fn put_f64(buffer: &mut [u8], offset: usize, value: f64) {
    if offset + core::mem::size_of::<f64>() <= buffer.len() {
        unsafe {
            ptr::write_unaligned(buffer.as_mut_ptr().add(offset).cast::<f64>(), value);
        }
    }
}

pub(super) fn put_bool(buffer: &mut [u8], offset: usize, value: bool) {
    if offset < buffer.len() {
        buffer[offset] = u8::from(value);
    }
}
