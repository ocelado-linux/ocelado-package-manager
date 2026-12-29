//! Why something failed, from what zypper and transactional-update print.
//! The interface has the words for each reason.

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Reason {
    Network,
    Space,
    Busy,
    Key,
    Dependencies,
    /// The repositories changed since the summary was shown.
    PlanChanged,
    /// The plan would remove something the system needs to boot or update.
    Blocked,
    /// transactional-update finished but there is no new snapshot.
    Discarded,
    Cancelled,
    NotAllowed,
    Unknown,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Failure {
    pub reason: Reason,
    /// The line that explains it, as printed. May be empty.
    pub detail: String,
}

/// Exit codes of ocelado-package-helper, away from those of zypper,
/// transactional-update and pkexec.
pub mod exit {
    pub const BUSY: i32 = 40;
    /// ocelado-update (ocelado-release 1.66): another one is running.
    pub const UPDATE_BUSY: i32 = 75;
    pub const BLOCKED: i32 = 41;
    pub const PLAN_CHANGED: i32 = 42;
    pub const SPACE: i32 = 43;
    pub const DISCARDED: i32 = 44;
    pub const DEPENDENCIES: i32 = 45;
    pub const KEY: i32 = 46;
}

const PATTERNS: &[(Reason, &[&str])] = &[
    (Reason::Space, &["no space left", "not enough disk space", "not enough space", " on the / filesystem", "needs more space"]),
    (Reason::Busy, &["couldn't get lock", "system management is locked", "another instance already running"]),
    (
        Reason::Key,
        &["signature verification failed", "unknown key", "unknown gnupg key", "untrusted key", "is not signed", "invalid signature", "key is not trusted"],
    ),
    (
        Reason::Network,
        &[
            "download (curl) error", "could not resolve", "couldn't resolve", "connection failed", "connection timed out", "timeout exceeded",
            "failed to connect", "network is unreachable", "valid metadata not found", "failed to retrieve", "failed to download",
        ],
    ),
    (Reason::Dependencies, &["problem: ", "choose from above solutions"]),
];

pub fn classify(log: &str, code: i32) -> Failure {
    let by_code = match code {
        exit::BUSY | exit::UPDATE_BUSY | 7 => Some(Reason::Busy),
        exit::BLOCKED => Some(Reason::Blocked),
        exit::PLAN_CHANGED => Some(Reason::PlanChanged),
        exit::SPACE => Some(Reason::Space),
        exit::DISCARDED => Some(Reason::Discarded),
        exit::DEPENDENCIES => Some(Reason::Dependencies),
        exit::KEY => Some(Reason::Key),
        126 => Some(Reason::Cancelled),
        127 => Some(Reason::NotAllowed),
        _ => None,
    };
    let plain = log.replace("&apos;", "'").replace("&quot;", "\"");
    let line_with = |words: &[&str]| {
        plain.lines().find(|l| {
            let l = l.to_lowercase();
            words.iter().any(|w| l.contains(w))
        })
    };
    let found = PATTERNS.iter().find_map(|(reason, words)| line_with(words).map(|l| (*reason, l)));
    let last_error = || plain.lines().rev().find(|l| l.to_lowercase().contains("error")).unwrap_or("");
    let (reason, line) = match (by_code, found) {
        (Some(r), Some((f, l))) if r == f => (r, l),
        (Some(r), _) => (r, last_error()),
        (None, Some((r, l))) => (r, l),
        (None, None) => (Reason::Unknown, last_error()),
    };
    Failure { reason, detail: strip_tags(line).trim().to_string() }
}

fn strip_tags(line: &str) -> String {
    let mut out = String::new();
    let mut inside = false;
    for c in line.chars() {
        match c {
            '<' => inside = true,
            '>' if inside => inside = false,
            _ if !inside => out.push(c),
            _ => {}
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reasons() {
        let r = |log: &str, code| classify(log, code).reason;
        assert_eq!(r("Download (curl) error for 'https://x'\nERROR: zypper install failed with exit code 4!", 1), Reason::Network);
        assert_eq!(r("Couldn't get lock, is another instance already running?", 1), Reason::Busy);
        assert_eq!(r("error: unpacking failed: cpio: write failed - No space left on device", 1), Reason::Space);
        assert_eq!(r("Signature verification failed for file 'repomd.xml'", 4), Reason::Key);
        assert_eq!(r("", 126), Reason::Cancelled);
        for busy in [exit::BUSY, 75, 7] {
            assert_eq!(r("", busy), Reason::Busy);
        }
        assert_eq!(r("", exit::PLAN_CHANGED), Reason::PlanChanged);
        assert_eq!(r("something odd", 1), Reason::Unknown);
        let f = classify("a\n<message type=\"error\">Timeout exceeded when accessing &apos;x&apos;</message>", 4);
        assert_eq!(f.detail, "Timeout exceeded when accessing 'x'");
    }
}
