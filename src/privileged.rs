//! Runs the root helpers through pkexec. The interface never runs as root;
//! polkit decides whether a password is asked (see data/*.policy).

use ocelado_package_core::errors::{self, Failure};
use serde::de::DeserializeOwned;
use std::io::{BufRead, BufReader};
use std::path::PathBuf;
use std::process::{Command, Stdio};

/// Read-only, no password.
const QUERY: &str = "ocelado-package-query";
/// Changes the system, asks for the password.
const HELPER: &str = "ocelado-package-helper";

fn helper(name: &str) -> Command {
    // For development; pkexec still needs a policy for that path
    let dir = std::env::var_os("OCELADO_PACKAGE_LIBEXEC")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("/usr/libexec/ocelado-package"));
    let mut c = Command::new("pkexec");
    c.arg(dir.join(name)).stdin(Stdio::null());
    c
}

/// Asks the read-only helper something and reads its JSON answer.
pub fn query<T: DeserializeOwned>(args: &[&str]) -> Result<T, Failure> {
    let unknown = |detail: String| Failure { reason: errors::Reason::Unknown, detail };
    let out = helper(QUERY).args(args).output().map_err(|e| unknown(format!("pkexec: {e}")))?;
    if !out.status.success() {
        let text = String::from_utf8_lossy(&out.stderr);
        let mut failure = errors::classify(&text, out.status.code().unwrap_or(-1));
        if failure.detail.is_empty() {
            failure.detail = text.lines().rev().find(|l| !l.trim().is_empty()).unwrap_or("").trim().to_string();
        }
        return Err(failure);
    }
    serde_json::from_slice(&out.stdout).map_err(|e| unknown(format!("{QUERY}: {e}")))
}

/// Runs a change, passing on every line it prints.
pub fn change(args: &[String], mut line: impl FnMut(&str)) -> Result<(), Failure> {
    let unknown = |e: std::io::Error| Failure { reason: errors::Reason::Unknown, detail: format!("pkexec: {e}") };
    let (reader, writer) = std::io::pipe().map_err(unknown)?;
    let mut child = {
        let mut c = helper(HELPER);
        c.args(args).stdout(writer.try_clone().map_err(unknown)?).stderr(writer);
        c.spawn().map_err(unknown)?
        // `c` and its copies of the writing end go away here
    };
    let mut log = String::new();
    let mut reader = BufReader::new(reader);
    let mut bytes = Vec::new();
    while reader.read_until(b'\n', &mut bytes).unwrap_or(0) > 0 {
        let text = String::from_utf8_lossy(&bytes);
        // rpm redraws its progress on the same line
        let text = text.trim_end().rsplit('\r').next().unwrap_or("").to_string();
        log.push_str(&text);
        log.push('\n');
        line(&text);
        bytes.clear();
    }
    let status = child.wait().map_err(unknown)?;
    if status.success() { Ok(()) } else { Err(errors::classify(&log, status.code().unwrap_or(-1))) }
}

/// transactional-update running for someone else. Read without root, as it
/// is checked every few seconds.
pub fn system_busy() -> bool {
    let lock = std::env::var("OCELADO_PACKAGE_LOCK").unwrap_or_else(|_| "/run/transactional-update.pid".into());
    std::fs::read_to_string(lock)
        .ok()
        .and_then(|s| s.lines().next()?.trim().parse::<u32>().ok())
        .is_some_and(|pid| std::path::Path::new(&format!("/proc/{pid}")).exists())
}
