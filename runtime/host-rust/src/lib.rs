//! Android NativeActivity host for the Rodin Flutter embedder.

mod activity;
mod app_metadata;
mod assets;
mod back_navigation;
mod backend_bridge;
mod bypass_tile;
mod egl;
mod engine;
mod ffi;
mod flutter_layout;
mod input;
mod jni_activity;
mod logging;
mod platform_bridge;
mod vsync;

pub use activity::ANativeActivity_onCreate;
pub use back_navigation::rodin_host_consume_back_request;
pub use back_navigation::rodin_host_set_back_intercept;
pub use ffi::AAsset;
pub use ffi::AAssetManager;
pub use ffi::AChoreographer;
pub use ffi::AConfiguration;
pub use ffi::AInputEvent;
pub use ffi::AInputQueue;
pub use ffi::ALooper;
pub use ffi::ANativeActivity;
pub use ffi::ANativeActivityCallbacks;
pub use ffi::ANativeWindow;
pub use ffi::ANativeWindowBuffer;
pub use ffi::ARect;
pub use jni_activity::rodin_host_haptic;
pub use jni_activity::rodin_host_haptic_ready;
pub use jni_activity::rodin_host_open_url_jni;
pub use jni_activity::rodin_host_photo_permission_state;
pub use jni_activity::rodin_host_request_photo_permission;
