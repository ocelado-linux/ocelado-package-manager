//! `zypper --xmlout search`, with and without versions, in one list.

use serde::{Deserialize, Serialize};
use std::collections::HashMap;

use crate::xml::{self, Node};

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct Found {
    pub name: String,
    pub version: String,
    pub repo: String,
    pub summary: String,
    pub installed: bool,
    pub essential: crate::essential::Level,
}

/// The packages found, and why some may be missing.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct Answer {
    pub found: Vec<Found>,
    pub error: Option<crate::errors::Failure>,
}

const MAX: usize = 200;

fn solvables(output: &str) -> Vec<HashMap<String, String>> {
    xml::nodes(output)
        .into_iter()
        .filter_map(|n| match n {
            // All are packages (search --type package). The kind cannot be
            // checked: zypper translates it, "paquete" in Spanish.
            Node::Open(tag, attrs) if tag == "solvable" => Some(attrs),
            _ => None,
        })
        .collect()
}

/// `plain` has the summaries; `detailed` (search -s) versions and
/// repositories. Best matches first.
pub fn merge(plain: &str, detailed: &str, words: &[String]) -> Vec<Found> {
    let get = |s: &HashMap<String, String>, k: &str| s.get(k).cloned().unwrap_or_default();
    let mut versions: HashMap<String, (String, String, bool)> = HashMap::new();
    for s in solvables(detailed) {
        let entry = (get(&s, "edition"), get(&s, "repository"), get(&s, "status") == "installed");
        // the first is zypper's preferred one; the installed one wins
        match versions.get(&get(&s, "name")) {
            Some((_, _, installed)) if *installed || !entry.2 => {}
            _ => {
                versions.insert(get(&s, "name"), entry);
            }
        }
    }
    let mut out: Vec<Found> = solvables(plain)
        .into_iter()
        .filter(|s| !["-debuginfo", "-debugsource"].iter().any(|e| get(s, "name").ends_with(e)))
        .map(|s| {
            let name = get(&s, "name");
            let (version, repo, _) = versions.get(&name).cloned().unwrap_or_default();
            Found {
                version: short_version(&version).to_string(),
                repo: if repo == "(System Packages)" || repo == "@System" { String::new() } else { repo },
                summary: get(&s, "summary"),
                installed: get(&s, "status") == "installed",
                essential: crate::essential::level(&name),
                name,
            }
        })
        .collect();
    let words: Vec<String> = words.iter().map(|w| w.to_lowercase()).collect();
    out.sort_by_cached_key(|f| (rank(f, &words), f.name.len(), f.name.clone()));
    out.dedup_by(|a, b| a.name == b.name);
    out.truncate(MAX);
    out
}

fn rank(f: &Found, words: &[String]) -> u8 {
    let name = f.name.to_lowercase();
    let summary = f.summary.to_lowercase();
    let side = ["-devel", "-lang", "-doc", "-32bit"].iter().any(|s| name.ends_with(s)) as u8 * 4;
    let base = if words.len() == 1 && name == words[0] {
        return 0;
    } else if words.iter().all(|w| name.starts_with(w.as_str())) {
        1
    } else if words.iter().all(|w| name.contains(w.as_str())) {
        2
    } else if words.iter().all(|w| summary.contains(w.as_str()) || name.contains(w.as_str())) {
        3
    } else {
        4
    };
    base + side
}

/// "25.12.0-1.1" → "25.12.0": the release number says nothing to a user.
pub fn short_version(edition: &str) -> &str {
    let v = edition.rsplit_once('-').map_or(edition, |(v, _)| v);
    v.split_once(':').map_or(v, |(_, v)| v)
}

/// What `zypper info --provides` says about one package.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct Details {
    pub description: String,
    pub size: String,
    /// AppStream ids and desktop files it carries: its names on Flathub.
    pub app_ids: Vec<String>,
}

pub fn parse_info(output: &str) -> Details {
    let text = xml::messages(output).into_iter().map(|(_, t)| t).find(|t| t.contains("Description ")).unwrap_or_default();
    let mut details = Details::default();
    let mut field = String::new();
    let mut description: Vec<String> = Vec::new();
    for line in text.lines() {
        let header = (!line.starts_with(' ')).then(|| line.split_once(':')).flatten();
        let value = if let Some((key, value)) = header {
            field = key.trim().to_string();
            value.trim()
        } else {
            line.trim()
        };
        match field.as_str() {
            "Installed Size" => details.size = value.to_string(),
            "Description" => description.push(value.to_string()),
            "Provides" => {
                for prefix in ["metainfo(", "appdata(", "application("] {
                    if let Some(id) = value.strip_prefix(prefix).and_then(|v| v.split_once(')')).map(|(v, _)| v) {
                        let id = [".metainfo.xml", ".appdata.xml", ".desktop"].iter().fold(id, |i, s| i.trim_end_matches(s));
                        if id.matches('.').count() >= 2 && !details.app_ids.iter().any(|x| x == id) {
                            details.app_ids.push(id.to_string());
                        }
                    }
                }
            }
            _ => {}
        }
    }
    details.description = paragraphs(&description);
    details
}

/// Joins lines wrapped at 80 columns; blank lines separate paragraphs.
fn paragraphs(lines: &[String]) -> String {
    let mut out = String::new();
    for line in lines {
        if line.is_empty() {
            if !out.is_empty() && !out.ends_with('\n') {
                out.push('\n');
            }
        } else {
            if !out.is_empty() && !out.ends_with('\n') {
                out.push(if line.starts_with(['*', '-']) { '\n' } else { ' ' });
            }
            out.push_str(line);
        }
    }
    out.trim().to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn noise_before_the_list() {
        for noise in ["", "a & b\n", "a & b && c &\n", "<message type=\"info\">x < y & z</message>\n", "Error: <foo\n"] {
            let xml = format!("<?xml version='1.0'?><stream>{noise}<solvable-list><solvable status=\"installed\" name=\"kde\" kind=\"package\"/></solvable-list></stream>");
            assert_eq!(merge(&xml, "", &["kde".into()]).len(), 1, "{noise:?}");
        }
    }

    #[test]
    fn merges_and_ranks() {
        let plain = r#"<stream><search-result version="0.0"><solvable-list>
            <solvable status="not-installed" name="ffmpeg-8" summary="Video tools" kind="paquete"/>
            <solvable status="not-installed" name="kdenlive-lang" summary="Translations" kind="package"/>
            <solvable status="installed" name="kdenlive" summary="Non-linear &quot;video&quot; editor" kind="package"/>
            <solvable status="not-installed" name="kdenlive-debuginfo" summary="" kind="package"/>
            </solvable-list></search-result></stream>"#;
        let detailed = r#"<stream><solvable-list>
            <solvable status="other-version" name="kdenlive" kind="package" edition="25.12.1-1.1" arch="x86_64" repository="oss"/>
            <solvable status="installed" name="kdenlive" kind="package" edition="25.12.0-1.1" arch="x86_64" repository="oss"/>
            <solvable status="not-installed" name="ffmpeg-8" kind="package" edition="8.0.1-2.1" arch="x86_64" repository="oss"/>
            </solvable-list></stream>"#;
        let found = merge(plain, detailed, &["kdenlive".into()]);
        assert_eq!(found.iter().map(|f| f.name.as_str()).collect::<Vec<_>>(), ["kdenlive", "ffmpeg-8", "kdenlive-lang"]);
        assert_eq!((found[0].version.as_str(), found[0].installed), ("25.12.0", true));
        assert_eq!(found[0].summary, "Non-linear \"video\" editor");
        assert_eq!(found[1].repo, "oss");
    }

    #[test]
    fn info() {
        let out = "<stream><message type=\"info\">Loading...</message>\n<message type=\"info\">Repository     : oss\nName           : kdenlive\nInstalled Size : 60.1 MiB\nSummary        : Editor\nDescription    : \n    Kdenlive is a video\n    editor.\n\n    Second one.\nProvides       : [3]\n    application()\n    application(org.kde.kdenlive.desktop)\n    metainfo(org.kde.kdenlive.appdata.xml)\n    kdenlive = 25.12\n</message></stream>";
        let d = parse_info(out);
        assert_eq!(d.description, "Kdenlive is a video editor.\nSecond one.");
        assert_eq!(d.size, "60.1 MiB");
        assert_eq!(d.app_ids, ["org.kde.kdenlive"]);
    }
}
