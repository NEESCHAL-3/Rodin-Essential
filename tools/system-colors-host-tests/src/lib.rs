//! Linux harness for the native backend cache and bypass tile helpers.
//! The daemon's palette transactions are tested in the daemon crate.
#![allow(dead_code)]

// URL launch belongs to the Android Activity, which this harness cannot link.
fn rodin_host_open_url_jni(_: i32) -> bool {
    false
}

#[path = "../../../runtime/host-rust/src/backend_bridge.rs"]
mod backend_bridge;
#[path = "../../../runtime/host-rust/src/bypass_tile.rs"]
mod bypass_tile;
