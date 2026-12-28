//! Snapshots worth showing: installations, updates and rollbacks. snapper
//! also takes one every hour ("timeline"); those only get in the way here.

use serde::{Deserialize, Serialize};
use serde_json::Value;

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct Entry {
    /// Snapshot created by the operation.
    pub snapshot: u64,
    pub installed: Vec<String>,
    pub removed: Vec<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Origin {
    /// Made with Ocelado Package: `installed` and `removed` say what.
    Packages,
    /// Any other transactional-update run: updates, mostly.
    Update,
    Rollback,
    /// Running or next one, made by something else (the installer…).
    Other,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Snapshot {
    pub number: u64,
    pub date: String,
    pub origin: Origin,
    pub installed: Vec<String>,
    pub removed: Vec<String>,
    /// Running now.
    pub active: bool,
    /// Used at the next boot.
    pub default: bool,
}

/// History written by the helper, one JSON object per line.
pub fn parse_history(text: &str) -> Vec<Entry> {
    text.lines().filter_map(|l| serde_json::from_str(l).ok()).collect()
}

/// Parses `snapper --jsonout list`, newest first.
pub fn parse(json: &str, history: &[Entry]) -> Vec<Snapshot> {
    let Ok(value) = serde_json::from_str::<Value>(json) else { return Vec::new() };
    let list = value.get("root").and_then(Value::as_array).or_else(|| value.as_object()?.values().find_map(Value::as_array));
    let mut out: Vec<Snapshot> = list
        .into_iter()
        .flatten()
        .filter_map(|s| {
            let number = s.get("number")?.as_u64().filter(|n| *n > 0)?;
            let text = |k: &str| s.get(k).and_then(Value::as_str).unwrap_or("");
            let flag = |k: &str| s.get(k).and_then(Value::as_bool).unwrap_or(false);
            let (active, default) = (flag("active"), flag("default"));
            let description = text("description").to_lowercase();
            let entry = history.iter().rev().find(|e| e.snapshot == number);
            let origin = if entry.is_some() {
                Origin::Packages
            } else if text("cleanup") == "timeline" || description == "timeline" {
                Origin::Other
            } else if description.starts_with("snapshot update of") {
                Origin::Update
            } else if description.contains("rollback") || description.starts_with("writable copy of") {
                Origin::Rollback
            } else {
                Origin::Other
            };
            if origin == Origin::Other && !active && !default {
                return None;
            }
            // left behind by an operation that did not finish
            let unfinished = s
                .get("userdata")
                .and_then(|u| u.get("transactional-update-in-progress"))
                .and_then(Value::as_str)
                .is_some_and(|v| v == "yes");
            if unfinished && !active && !default {
                return None;
            }
            Some(Snapshot {
                number,
                date: text("date").to_string(),
                origin,
                installed: entry.map(|e| e.installed.clone()).unwrap_or_default(),
                removed: entry.map(|e| e.removed.clone()).unwrap_or_default(),
                active,
                default,
            })
        })
        .collect();
    out.sort_by(|a, b| b.number.cmp(&a.number));
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    const LIST: &str = r#"{"root":[
        {"number":0,"default":false,"active":false,"date":"","description":"current","cleanup":"","userdata":null},
        {"number":1,"default":false,"active":false,"date":"d1","description":"first root filesystem","cleanup":"","userdata":null},
        {"number":39,"default":false,"active":false,"date":"d39","description":"Snapshot Update of #38","cleanup":"number","userdata":{"important":"yes"}},
        {"number":40,"default":false,"active":false,"date":"d40","description":"timeline","cleanup":"timeline","userdata":null},
        {"number":41,"default":false,"active":true,"date":"d41","description":"Snapshot Update of #39","cleanup":"number","userdata":null},
        {"number":42,"default":false,"active":false,"date":"d42","description":"timeline","cleanup":"timeline","userdata":null},
        {"number":43,"default":false,"active":false,"date":"d43","description":"Snapshot Update of #41","cleanup":"","userdata":{"transactional-update-in-progress":"yes"}},
        {"number":44,"default":true,"active":false,"date":"d44","description":"Snapshot Update of #41","cleanup":"","userdata":null}
    ]}"#;

    #[test]
    fn hides_timeline_and_unfinished() {
        let history = parse_history("{\"snapshot\":44,\"installed\":[\"kdenlive\"],\"removed\":[\"vlc\"]}\nbasura\n");
        let list = parse(LIST, &history);
        assert_eq!(list.iter().map(|s| s.number).collect::<Vec<_>>(), [44, 41, 39]);
        assert_eq!(list[0].origin, Origin::Packages);
        assert_eq!(list[0].installed, ["kdenlive"]);
        assert_eq!(list[1].origin, Origin::Update);
        assert!(list[0].default && list[1].active);
    }

    #[test]
    fn keeps_the_running_one_whatever_it_is() {
        let list = parse(r#"{"root":[{"number":7,"active":true,"default":true,"date":"d","description":"timeline","cleanup":"timeline"}]}"#, &[]);
        assert_eq!(list.len(), 1);
        assert!(parse("nada", &[]).is_empty());
    }
}
