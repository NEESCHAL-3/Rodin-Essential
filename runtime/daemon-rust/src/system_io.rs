use crate::service_control;
use std::fs;
use std::io::Read;
use std::path::Path;
use std::process::{Command as ProcessCommand, Output as ProcessOutput, Stdio};
use std::time::{Duration, Instant};

pub(super) fn read_trimmed<P: AsRef<Path>>(path: P) -> Result<String, String> {
    fs::read_to_string(path.as_ref())
        .map(|s| s.trim().to_string())
        .map_err(|e| format!("read {}: {e}", path.as_ref().display()))
}

pub(super) fn write_verified(path: &Path, value: &str) -> Result<String, String> {
    service_control::write(path, format!("{value}\n"))
        .map_err(|e| format!("write {}: {e}", path.display()))?;
    read_trimmed(path)
}

pub(super) fn read_i64(path: &Path) -> Option<i64> {
    read_trimmed(path).ok()?.parse::<i64>().ok()
}

pub(super) fn sanitize(value: String) -> String {
    value.replace(';', ",").replace(['\n', '\r'], " ")
}

pub(super) fn list_contains(path: &str, target: &str) -> bool {
    read_trimmed(path)
        .map(|v| {
            v.split_whitespace()
                .map(|x| x.trim_matches(&['[', ']'][..]))
                .any(|x| x == target)
        })
        .unwrap_or(false)
}

pub(super) fn valid_sysfs_option(value: &str) -> bool {
    !value.is_empty()
        && value.len() <= 64
        && value
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'-' | b'.'))
}

#[allow(dead_code)]
fn write_if_present(path: &str, value: &str) -> Result<bool, String> {
    let p = Path::new(path);
    if !p.exists() {
        return Ok(false);
    }
    service_control::write(p, format!("{value}\n")).map_err(|e| format!("write {path}: {e}"))?;
    Ok(true)
}

pub(super) fn run_process_with_timeout(
    program: &str,
    args: &[&str],
    timeout: Duration,
) -> Result<ProcessOutput, String> {
    let mut child = ProcessCommand::new(program)
        .args(args)
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|error| format!("{} {} spawn: {error}", program, args.join(" ")))?;

    let mut stdout = child
        .stdout
        .take()
        .ok_or_else(|| format!("{} {} stdout unavailable", program, args.join(" ")))?;
    let mut stderr = child
        .stderr
        .take()
        .ok_or_else(|| format!("{} {} stderr unavailable", program, args.join(" ")))?;
    let stdout_reader = std::thread::spawn(move || {
        let mut bytes = Vec::new();
        stdout.read_to_end(&mut bytes).map(|_| bytes)
    });
    let stderr_reader = std::thread::spawn(move || {
        let mut bytes = Vec::new();
        stderr.read_to_end(&mut bytes).map(|_| bytes)
    });

    let started = Instant::now();
    let status = loop {
        match child.try_wait() {
            Ok(Some(status)) => break status,
            Ok(None) if started.elapsed() < timeout => {
                std::thread::sleep(Duration::from_millis(10));
            }
            Ok(None) => {
                let _ = child.kill();
                let _ = child.wait();
                let _ = stdout_reader.join();
                let _ = stderr_reader.join();
                return Err(format!(
                    "{} {} timed out after {} ms",
                    program,
                    args.join(" "),
                    timeout.as_millis()
                ));
            }
            Err(error) => {
                let _ = child.kill();
                let _ = child.wait();
                let _ = stdout_reader.join();
                let _ = stderr_reader.join();
                return Err(format!("{} {} wait: {error}", program, args.join(" ")));
            }
        }
    };

    let stdout = stdout_reader
        .join()
        .map_err(|_| format!("{} {} stdout reader panicked", program, args.join(" ")))?
        .map_err(|error| format!("{} {} stdout: {error}", program, args.join(" ")))?;
    let stderr = stderr_reader
        .join()
        .map_err(|_| format!("{} {} stderr reader panicked", program, args.join(" ")))?
        .map_err(|error| format!("{} {} stderr: {error}", program, args.join(" ")))?;

    Ok(ProcessOutput {
        status,
        stdout,
        stderr,
    })
}
