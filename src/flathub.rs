//! Whether a package is also an app on Flathub, and installing it from
//! there: in the user's own Flatpak installation, without a password, like
//! ocelado-hello does.

use std::collections::HashSet;
use std::process::{Command, Stdio};
use std::sync::OnceLock;

const REPO: &str = "https://dl.flathub.org/repo/flathub.flatpakrepo";

fn flatpak(args: &[&str]) -> Result<String, String> {
    let out = Command::new("flatpak").args(args).stdin(Stdio::null()).output().map_err(|e| format!("flatpak: {e}"))?;
    if out.status.success() {
        return Ok(String::from_utf8_lossy(&out.stdout).into_owned());
    }
    let text = String::from_utf8_lossy(&out.stderr).into_owned();
    Err(text.lines().rev().find(|l| !l.trim().is_empty()).unwrap_or("flatpak").trim().to_string())
}

/// Every app on Flathub. Asked once; not remembered if it fails, so that it
/// is tried again when the network is back.
fn catalogue() -> Option<&'static HashSet<String>> {
    static APPS: OnceLock<HashSet<String>> = OnceLock::new();
    if APPS.get().is_none() {
        let list = flatpak(&["remote-ls", "--app", "--columns=application", "flathub"]).ok()?;
        let apps: HashSet<String> = list.lines().map(|l| l.trim().to_string()).filter(|l| l.contains('.')).collect();
        if !apps.is_empty() {
            let _ = APPS.set(apps);
        }
    }
    APPS.get()
}

/// The Flathub app among the ids a package provides. An exact id: a similar
/// name could be another app.
pub fn find(ids: &[String]) -> Option<String> {
    if ids.is_empty() {
        return None;
    }
    let apps = catalogue()?;
    ids.iter().find(|id| apps.contains(*id)).cloned()
}

pub fn installed(id: &str) -> bool {
    flatpak(&["info", id]).is_ok()
}

pub fn install(id: &str) -> Result<(), String> {
    // Same shape as the ids that `find` returns; never an option
    if !id.starts_with(|c: char| c.is_ascii_alphanumeric()) || !id.contains('.') {
        return Err("flatpak".into());
    }
    flatpak(&["remote-add", "--user", "--if-not-exists", "flathub", REPO])?;
    flatpak(&["install", "--user", "-y", "--noninteractive", "flathub", id]).map(|_| ())
}
