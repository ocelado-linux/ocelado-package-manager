//! Everything about packages and snapshots that needs neither root nor Qt:
//! what zypper and snapper print turned into data, the rules that protect
//! the system, and validation of what reaches the root helpers.

pub mod errors;
pub mod essential;
pub mod keys;
pub mod plan;
pub mod progress;
pub mod search;
pub mod snapshots;
pub mod validate;
pub mod xml;

use serde::{Deserialize, Serialize};

/// Which snapshot is running, which one starts next, and whether something
/// is already changing the system.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct Status {
    pub booted: u64,
    pub default: u64,
    /// Changes waiting for a reboot.
    pub pending: bool,
    /// transactional-update is running (background update, another app).
    pub busy: bool,
}

/// An installed package, compared between the running system and the one
/// that starts at the next boot.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Installed {
    pub name: String,
    pub version: String,
    pub size: u64,
    pub summary: String,
    pub state: InstalledState,
    /// Chosen by someone, not pulled in as a dependency.
    pub by_user: bool,
    pub essential: essential::Level,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum InstalledState {
    /// In the running system and in the next one.
    Current,
    /// Only in the next one: arrives with the reboot.
    Arriving,
    /// Only in the running one: leaves with the reboot.
    Leaving,
    /// In both, with another version after the reboot.
    Changing,
}
