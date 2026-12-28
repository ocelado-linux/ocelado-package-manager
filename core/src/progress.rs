//! Progress of an operation, from the lines zypper prints while it works.

use serde::Serialize;

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Stage {
    #[default]
    Prepare,
    Download,
    Install,
    Finish,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize)]
pub struct Progress {
    pub stage: Stage,
    /// Package being handled, if any, and whether it is on its way out.
    pub package: String,
    pub removing: bool,
    pub current: u32,
    pub total: u32,
}

/// "(3/16)" anywhere in the line.
fn counter(line: &str) -> Option<(u32, u32)> {
    line.match_indices('(').find_map(|(i, _)| {
        let (inside, _) = line[i + 1..].split_once(')')?;
        let (a, b) = inside.trim().split_once('/')?;
        let (a, b) = (a.trim().parse().ok()?, b.trim().parse().ok()?);
        (b > 0 && a <= b).then_some((a, b))
    })
}

fn word_after<'a>(line: &'a str, label: &str) -> Option<&'a str> {
    line.split_once(label)?.1.split_whitespace().next()
}

impl Progress {
    /// Updates from one line; true when something changed.
    pub fn feed(&mut self, line: &str) -> bool {
        let before = self.clone();
        let found = [("Retrieving: ", Stage::Download, false), ("Installing: ", Stage::Install, false), ("Removing: ", Stage::Install, true)]
            .into_iter()
            .find_map(|(label, stage, removing)| word_after(line, label).map(|p| (p, stage, removing)));
        if let Some((package, stage, removing)) = found {
            if let Some((current, total)) = counter(line) {
                self.stage = stage;
                self.removing = removing;
                self.package = crate::plan::name_of(package);
                (self.current, self.total) = (current, total);
            }
        } else if self.stage == Stage::Install
            && ["Trying to rebuild kdump", "New default snapshot", "transactional-update finished", "Creating a new initrd"].iter().any(|m| line.contains(m))
        {
            *self = Progress { stage: Stage::Finish, ..Default::default() };
        }
        *self != before
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn follows_zypper() {
        let mut p = Progress::default();
        assert!(!p.feed("Resolving package dependencies..."));
        assert!(p.feed("Retrieving: mlt-7.34.1-1.1.x86_64 (Main Repository (OSS)) (2/14), 3.1 MiB"));
        assert_eq!((p.stage, p.package.as_str(), p.current, p.total), (Stage::Download, "mlt", 2, 14));
        assert!(p.feed("(9/16) Installing: kdenlive-25.12.0-1.1.x86_64 [...done]"));
        assert_eq!((p.stage, p.package.as_str(), p.current, p.total), (Stage::Install, "kdenlive", 9, 16));
        assert!(p.feed("( 1/16) Removing: vlc-3.0.21-1.x86_64 [.done]"));
        assert!(p.removing);
        assert!(p.feed("New default snapshot is #42 (/.snapshots/42/snapshot)."));
        assert_eq!(p.stage, Stage::Finish);
    }
}
