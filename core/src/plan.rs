//! What would happen: `zypper --xmlout install --dry-run` turned into a
//! plan, or into the choices of a dependency conflict.

use serde::{Deserialize, Serialize};
use std::collections::BTreeSet;

use crate::essential::{self, Level};
use crate::xml::{self, Node};

/// What the user has put in the cart.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct Cart {
    pub install: Vec<String>,
    pub remove: Vec<String>,
}

impl Cart {
    /// zypper's arguments: names to install, and names to remove with a "-"
    /// in front. Not "~": zypper ignores it without a word. "--name" stops
    /// it from picking another package that merely provides that name.
    pub fn zypper_args(&self) -> Vec<String> {
        let mut args = vec!["--name".to_string(), "--".to_string()];
        args.extend(self.install.iter().cloned());
        args.extend(self.remove.iter().map(|n| format!("-{n}")));
        args
    }

    pub fn is_empty(&self) -> bool {
        self.install.is_empty() && self.remove.is_empty()
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Kind {
    Install,
    Remove,
    Upgrade,
    Downgrade,
    /// Same version again, or from another vendor or architecture.
    Replace,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Change {
    pub kind: Kind,
    pub name: String,
    pub version: String,
    pub old_version: String,
    pub arch: String,
    pub repo: String,
    /// The user asked for it; otherwise it is a consequence.
    pub chosen: bool,
    pub essential: Level,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct Plan {
    pub changes: Vec<Change>,
    pub download: u64,
    /// Bytes on disk, negative when space is freed.
    pub space: i64,
}

impl Plan {
    /// Packages that would go and must not: the plan cannot be applied.
    pub fn blocked(&self) -> Vec<&str> {
        self.removed_at(Level::Blocked)
    }

    /// Packages that would go and need an explicit confirmation.
    pub fn to_confirm(&self) -> Vec<&str> {
        self.removed_at(Level::Confirm)
    }

    fn removed_at(&self, level: Level) -> Vec<&str> {
        self.changes.iter().filter(|c| c.kind == Kind::Remove && c.essential == level).map(|c| c.name.as_str()).collect()
    }

    /// Identifies exactly these changes, so that what is applied is what
    /// the user saw even if the repositories changed in between.
    pub fn id(&self) -> String {
        let lines: BTreeSet<String> = self
            .changes
            .iter()
            .map(|c| format!("{:?} {} {} {}", c.kind, c.name, c.version, c.arch))
            .collect();
        // FNV-1a: detects differences, it is not a security boundary (the
        // helper computes the plan again and applies its own rules)
        let hash = lines.iter().flat_map(|l| l.bytes().chain([b'\n'])).fold(0xcbf29ce484222325u64, |h, b| {
            (h ^ u64::from(b)).wrapping_mul(0x100000001b3)
        });
        format!("{hash:016x}")
    }

    /// Free space needed: packages are downloaded first, then unpacked.
    pub fn space_needed(&self) -> u64 {
        const MARGIN: u64 = 500_000_000;
        self.download + self.space.max(0) as u64 + MARGIN
    }
}

/// One thing a solution does. The first three can be done by changing the
/// cart; the rest is only shown.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case", tag = "do", content = "what")]
pub enum Action {
    Remove(String),
    DontInstall(String),
    Keep(String),
    Other(String),
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Solution {
    pub actions: Vec<Action>,
    /// The app can apply it. Breaking dependencies on purpose never is.
    pub supported: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Problem {
    pub description: String,
    pub solutions: Vec<Solution>,
    /// zypper's own words.
    pub raw: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case", tag = "result")]
pub enum Simulation {
    Plan { plan: Plan, id: String, blocked: Vec<String>, confirm: Vec<String>, needed: u64, free: u64 },
    Nothing,
    Conflict { problems: Vec<Problem> },
    NotFound { names: Vec<String> },
    Error { error: crate::errors::Failure },
}

fn section_kind(tag: &str) -> Option<Kind> {
    Some(match tag {
        "to-install" => Kind::Install,
        "to-remove" => Kind::Remove,
        "to-upgrade" => Kind::Upgrade,
        "to-downgrade" => Kind::Downgrade,
        "to-reinstall" | "to-change-arch" | "to-change-vendor" => Kind::Replace,
        _ => return None,
    })
}

/// Turns the dry run into a result. `code` is zypper's exit code.
pub fn parse(output: &str, code: i32, cart: &Cart, free: u64) -> Simulation {
    let mut plan = Plan::default();
    let mut has_summary = false;
    let mut section = None;
    let mut problems = Vec::new();
    let mut description: Option<String> = None;
    let mut in_prompt = false;
    for node in xml::nodes(output) {
        match node {
            Node::Open(tag, attrs) => {
                let attr = |k: &str| attrs.get(k).cloned().unwrap_or_default();
                match tag.as_str() {
                    "install-summary" => {
                        has_summary = true;
                        plan.download = attr("download-size").parse().unwrap_or(0);
                        plan.space = attr("space-usage-diff").parse().unwrap_or(0);
                    }
                    "prompt" => in_prompt = true,
                    "description" if in_prompt => description = Some(String::new()),
                    "solvable" if attr("type") == "package" => {
                        if let Some(kind) = section {
                            let name = attr("name");
                            let chosen = match kind {
                                Kind::Remove => cart.remove.contains(&name),
                                _ => cart.install.contains(&name),
                            };
                            let old = attr("edition-old");
                            plan.changes.push(Change {
                                kind,
                                chosen,
                                essential: essential::level(&name),
                                name,
                                version: attr("edition"),
                                // upgrades of the same version carry it too
                                old_version: old,
                                arch: attr("arch"),
                                repo: attr("repository"),
                            });
                        }
                    }
                    other => section = section_kind(other).or(section),
                }
            }
            Node::Text(t) => {
                if let Some(d) = description.as_mut() {
                    d.push_str(&t);
                }
            }
            Node::Close(tag) => match tag.as_str() {
                "prompt" => in_prompt = false,
                "description" => {
                    if let Some(problem) = description.take().and_then(|d| parse_problem(&d)) {
                        problems.push(problem);
                    }
                }
                t if section_kind(t).is_some() => section = None,
                _ => {}
            },
        }
    }
    if !problems.is_empty() {
        return Simulation::Conflict { problems };
    }
    if code == 104 {
        // "No provider of 'x' found." / "'x' not found in package names."
        let all = xml::messages(output).into_iter().map(|(_, t)| t).collect::<Vec<_>>().join("\n");
        let names = cart
            .install
            .iter()
            .chain(&cart.remove)
            .filter(|n| all.contains(&format!("'{n}' not found")) || all.contains(&format!("'-{n}' not found")) || all.contains(&format!("'{n}' found")))
            .cloned()
            .collect();
        return Simulation::NotFound { names };
    }
    if code != 0 {
        return Simulation::Error { error: crate::errors::classify(output, code) };
    }
    if !has_summary || plan.changes.is_empty() {
        return Simulation::Nothing;
    }
    plan.changes.sort_by(|a, b| (!a.chosen, a.kind, &a.name).cmp(&(!b.chosen, b.kind, &b.name)));
    let own = |v: Vec<&str>| v.into_iter().map(str::to_string).collect::<Vec<_>>();
    Simulation::Plan {
        id: plan.id(),
        blocked: own(plan.blocked()),
        confirm: own(plan.to_confirm()),
        needed: plan.space_needed(),
        free,
        plan,
    }
}

/// "libold-1.2-3.noarch" → "libold". Text without a version is a name.
pub fn name_of(nvra: &str) -> String {
    let text = nvra.trim().trim_start_matches("package:");
    let Some((nvr, arch)) = text.rsplit_once('.') else { return text.into() };
    // "name-version-release.arch[repository]"
    let arch = arch.split('[').next().unwrap_or(arch);
    if !["noarch", "x86_64", "x86_64_v2", "x86_64_v3", "i586", "i686", "aarch64"].contains(&arch) {
        return text.into();
    }
    let mut parts = nvr.rsplitn(3, '-');
    match (parts.next(), parts.next(), parts.next()) {
        (Some(_), Some(_), Some(name)) => name.into(),
        _ => text.into(),
    }
}

fn parse_action(line: &str) -> Action {
    let line = line.trim();
    let target = |prefix: &str| line.strip_prefix(prefix).map(name_of).filter(|n| crate::validate::package_name(n));
    if let Some(n) = target("deinstallation of ") {
        Action::Remove(n)
    } else if let Some(n) = target("do not install ") {
        Action::DontInstall(n)
    } else if let Some(n) = target("keep ") {
        Action::Keep(n)
    } else {
        Action::Other(line.to_string())
    }
}

fn parse_problem(text: &str) -> Option<Problem> {
    let raw = text.trim();
    let rest = raw.find("Problem: ").or_else(|| raw.starts_with("Problem").then_some(0)).map(|i| &raw[i..])?;
    let mut description = String::new();
    let mut solutions: Vec<Vec<String>> = Vec::new();
    for line in rest.lines() {
        let trimmed = line.trim();
        let solution = trimmed.strip_prefix("Solution ").and_then(|s| {
            let (number, text) = s.split_once(':')?;
            number.chars().all(|c| c.is_ascii_digit()).then_some(text.trim())
        });
        if let Some(text) = solution {
            solutions.push(Vec::new());
            if !text.is_empty() && !text.starts_with("Following actions will be done") {
                solutions.last_mut()?.push(text.to_string());
            }
        } else if let Some(current) = solutions.last_mut() {
            if !trimmed.is_empty() {
                current.push(trimmed.to_string());
            }
        } else if !trimmed.is_empty() {
            if !description.is_empty() {
                description.push('\n');
            }
            description.push_str(trimmed.trim_start_matches("Problem: "));
        }
    }
    let solutions = solutions
        .into_iter()
        .map(|lines| {
            let actions: Vec<Action> = lines.iter().map(|l| parse_action(l)).collect();
            let supported = !actions.is_empty() && actions.iter().all(|a| !matches!(a, Action::Other(_)));
            Solution { actions, supported }
        })
        .collect();
    Some(Problem { description, solutions, raw: rest.to_string() })
}

/// The cart after choosing a solution.
pub fn apply_solution(cart: &Cart, solution: &Solution) -> Cart {
    let mut cart = cart.clone();
    for action in &solution.actions {
        match action {
            Action::Remove(n) => {
                cart.install.retain(|x| x != n);
                if !cart.remove.contains(n) {
                    cart.remove.push(n.clone());
                }
            }
            Action::DontInstall(n) => cart.install.retain(|x| x != n),
            Action::Keep(n) => cart.remove.retain(|x| x != n),
            Action::Other(_) => {}
        }
    }
    cart
}

#[cfg(test)]
mod tests {
    use super::*;

    fn cart(install: &[&str], remove: &[&str]) -> Cart {
        let v = |l: &[&str]| l.iter().map(|s| s.to_string()).collect();
        Cart { install: v(install), remove: v(remove) }
    }

    // Real output of zypper 1.14.68 (see tests/zypper.sh)
    const PLAN: &str = r#"<?xml version='1.0'?>
<stream>
<message type="info">Resolving package dependencies...</message>
<install-summary download-size="5566" space-usage-diff="-2048" packages-to-change="2" need-restart="0" need-reboot="0">
<to-upgrade>
<solvable type="package" name="libplacebo" edition="7.351-1" arch="x86_64" repository="oss" edition-old="7.349-1" arch-old="x86_64" summary="x"/>
</to-upgrade>
<to-install>
<solvable type="package" name="appB" edition="1-1" arch="noarch" repository="prueba" summary="appB">
<description>x</description></solvable>
<solvable type="package" name="libdep" edition="1-1" arch="noarch" repository="prueba" summary="d"/>
</to-install>
<to-remove>
<solvable type="package" name="appA" edition="1-1" arch="noarch" repository="@System" summary="appA">
<description>x</description></solvable>
<solvable type="package" name="plasma6-desktop" edition="6.5-1" arch="x86_64" repository="@System"/>
<solvable type="pattern" name="desktop" edition="1" arch="x86_64" repository="@System"/>
</to-remove>
</install-summary>
<prompt id="0">
<text>Continue?</text>
<option default="1" value="y" desc="Yes, accept the summary and proceed."/>
</prompt>
</stream>"#;

    const CONFLICT: &str = r#"<?xml version='1.0'?>
<stream>
<message type="info">Resolving package dependencies...</message>
<prompt id="1">
<description>Problem: the to be installed wantsnew-1-1.noarch requires &apos;libnew&apos;, but this requirement cannot be provided
  not installable providers: libnew-1-1.noarch[prueba]
 Solution 1: Following actions will be done:
  deinstallation of libold-1-1.noarch
  deinstallation of needsold-1-1.noarch
 Solution 2: do not install wantsnew-1-1.noarch
 Solution 3: break wantsnew-1-1.noarch by ignoring some of its dependencies
</description>
<text>Choose from above solutions by number or cancel</text>
<option value="1" desc="Choose solution 1"/>
<option default="1" value="c" desc="Choose no solution and cancel."/>
</prompt>
</stream>"#;

    #[test]
    fn arguments() {
        assert_eq!(cart(&["b"], &["a"]).zypper_args(), ["--name", "--", "b", "-a"]);
    }

    #[test]
    fn plan() {
        let Simulation::Plan { plan, blocked, confirm, free, .. } = parse(PLAN, 0, &cart(&["appB"], &["appA"]), 7) else {
            panic!()
        };
        assert_eq!((plan.download, plan.space, free), (5566, -2048, 7));
        let short: Vec<_> = plan.changes.iter().map(|c| (c.kind, c.name.as_str(), c.chosen)).collect();
        assert_eq!(
            short,
            [
                (Kind::Install, "appB", true),
                (Kind::Remove, "appA", true),
                (Kind::Install, "libdep", false),
                (Kind::Remove, "plasma6-desktop", false),
                (Kind::Upgrade, "libplacebo", false),
            ]
        );
        assert_eq!(plan.changes[4].old_version, "7.349-1");
        assert!(blocked.is_empty());
        assert_eq!(confirm, ["plasma6-desktop"]);
    }

    #[test]
    fn plan_id_changes_with_the_plan() {
        let get = |xml: &str| match parse(xml, 0, &Cart::default(), 0) {
            Simulation::Plan { id, .. } => id,
            _ => panic!(),
        };
        assert_eq!(get(PLAN), get(PLAN));
        assert_ne!(get(PLAN), get(&PLAN.replace("7.351-1", "7.352-1")));
    }

    #[test]
    fn blocked_even_as_a_consequence() {
        let xml = PLAN.replace("name=\"plasma6-desktop\"", "name=\"kernel-default\"");
        let Simulation::Plan { blocked, .. } = parse(&xml, 0, &cart(&["appB"], &[]), 0) else { panic!() };
        assert_eq!(blocked, ["kernel-default"]);
    }

    #[test]
    fn conflict_offers_choices_and_never_breaks_dependencies() {
        let c = cart(&["wantsnew", "extra"], &[]);
        let Simulation::Conflict { problems } = parse(CONFLICT, 4, &c, 0) else { panic!() };
        let p = &problems[0];
        assert!(p.description.starts_with("the to be installed wantsnew-1-1.noarch requires 'libnew'"));
        assert_eq!(p.solutions.len(), 3);
        assert_eq!(p.solutions[0].actions, [Action::Remove("libold".into()), Action::Remove("needsold".into())]);
        assert!(p.solutions[0].supported && p.solutions[1].supported && !p.solutions[2].supported);
        assert_eq!(apply_solution(&c, &p.solutions[0]), cart(&["wantsnew", "extra"], &["libold", "needsold"]));
        assert_eq!(apply_solution(&c, &p.solutions[1]), cart(&["extra"], &[]));
    }

    #[test]
    fn nothing_missing_and_error() {
        assert_eq!(parse("<stream></stream>", 0, &Cart::default(), 0), Simulation::Nothing);
        let xml = "<stream><message type=\"error\">Package &apos;zz&apos; not found.</message></stream>";
        assert_eq!(parse(xml, 104, &cart(&["zz", "ok"], &[]), 0), Simulation::NotFound { names: vec!["zz".into()] });
        assert!(matches!(parse("", 7, &Cart::default(), 0), Simulation::Error { .. }));
    }

    #[test]
    fn names_from_nvra() {
        assert_eq!(name_of("patterns-ogc-handheld-kde-1.0-3.1.x86_64"), "patterns-ogc-handheld-kde");
        assert_eq!(name_of("libnew-1-1.noarch[prueba]"), "libnew");
        assert_eq!(name_of("kdenlive"), "kdenlive");
        assert_eq!(name_of("python3.13"), "python3.13");
    }
}
