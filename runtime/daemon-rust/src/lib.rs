//! Privileged Rodin daemon library and command entry points.

mod app_controls;
mod app_runtime;
mod background;
mod bypass_policy;
mod charging;
mod cpu;
mod dispatch;
mod display;
mod game_monitor;
mod gpu;
mod ipc;
mod memory;
mod persistence;
mod profile;
mod service_control;
mod service_lifecycle;
mod subsystem_clocks;
mod system_colors;
mod system_io;
mod telemetry;
mod touch;
mod touch_resampler;
mod vendor_binder;

#[cfg(test)]
mod tests;

pub use background::start_background_services;
pub use dispatch::handle_command;
pub use ipc::accept_stream;
pub use ipc::bind_listener;
pub use ipc::connect_stream;
pub use ipc::serve_client;
pub use profile::apply_performance_profile;
pub use profile::enforce_performance_profile;

pub const SOCKET_NAME: &str = "rodin_essentiald_v15";
pub const REVERSE_SOCKET_NAME: &str = "rodin_essential_app_v15";
pub const PROTOCOL_VERSION: &str = "13.6";
