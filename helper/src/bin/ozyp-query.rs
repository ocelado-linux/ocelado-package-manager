//! Read-only questions that need root: the snapshots folder is closed to
//! users and zypper only simulates as root. Runs through pkexec without a
//! password (polkit action org.ocelado.ozyp.query).
//!
//!   status                          running and next snapshot
//!   snapshots                       installations, updates and rollbacks
//!   installed                       packages now and after the reboot
//!   search WORD...                  search the enabled repositories
//!   info NAME                       description and Flathub ids
//!   simulate --install ... --remove ...
//!   refresh                         download repository data, list new keys

use ozyp_core::{Installed, InstalledState, essential, keys, search, validate};
use ozyp_helper::*;
use std::collections::{BTreeMap, HashSet};
use std::path::Path;
use std::process::ExitCode;

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => fail("ozyp-query", &e),
    }
}

fn run() -> Result<(), String> {
    require_root()?;
    let args: Vec<String> = std::env::args().skip(1).collect();
    let (cmd, rest) = args.split_first().ok_or("missing command")?;
    let p = Paths::get();
    let status = status(&p)?;
    match (cmd.as_str(), rest) {
        ("status", []) => print(&status),
        ("snapshots", []) => print(&list_snapshots(&p)?),
        ("installed", []) => print(&installed(&p, &status)?),
        ("search", words) => {
            let words = validate::search_words(&words.join(" ")).ok_or("nothing to search for")?;
            let root = p.next_root(&status);
            let ask = |detailed: bool| -> Result<String, String> {
                let mut c = zypper(&p, &root)?;
                // summaries in the user's language when the repository has
                // them; the other one in English, to understand its errors
                if let Some(lang) = user_language().filter(|_| !detailed) {
                    c.env("LC_ALL", lang);
                }
                c.args(["--no-refresh", "search", "--type", "package", "--search-descriptions"]);
                if detailed {
                    c.arg("--details");
                }
                let out = c.arg("--").args(&words).output().map_err(|e| format!("zypper: {e}"))?;
                match out.status.code() {
                    Some(0 | 104 | 106) => Ok(stdout_of(&out)),
                    // 6: no repositories defined
                    Some(6) => Err("no repositories".into()),
                    code => Err(format!("zypper search: {code:?}\n{}", stdout_of(&out))),
                }
            };
            let detailed = ask(true)?;
            let plain = if detailed.contains("<solvable ") { ask(false)? } else { String::new() };
            let found = search::merge(&plain, &detailed, &words);
            if found.is_empty() && !plain.is_empty() {
                return Err(format!("cannot understand zypper: {}", plain.chars().take(500).collect::<String>()));
            }
            // "Nothing found" must not hide that there was nowhere to look
            let errors = ozyp_core::xml::errors(&detailed);
            let error = errors.lines().next().map(|first| {
                let mut failure = ozyp_core::errors::classify(&errors, 0);
                if failure.detail.is_empty() {
                    failure.detail = first.to_string();
                }
                failure
            });
            print(&search::Answer { found, error })
        }
        ("info", [name]) => {
            if !validate::package_name(name) {
                return Err("not a package name".into());
            }
            let out = zypper(&p, &p.next_root(&status))?
                .args(["--no-refresh", "info", "--type", "package", "--provides", "--", name])
                .output()
                .map_err(|e| format!("zypper: {e}"))?;
            print(&search::parse_info(&stdout_of(&out)))
        }
        ("simulate", cart) => {
            let cart = parse_cart(cart)?;
            print(&simulate(&p, &status, &cart)?.0)
        }
        ("refresh", []) => {
            let out = zypper(&p, &p.next_root(&status))?
                .args(["--non-interactive", "refresh"])
                .output()
                .map_err(|e| format!("zypper: {e}"))?;
            let text = stdout_of(&out);
            let code = out.status.code().unwrap_or(-1);
            let error = (code != 0).then(|| ozyp_core::errors::classify(&text, code));
            print(&serde_json::json!({ "keys": keys::parse(&text), "error": error }))
        }
        _ => Err("unknown command".into()),
    }
}

/// pkexec keeps LANG; anything odd is ignored.
fn user_language() -> Option<String> {
    let lang = std::env::var("LANG").ok()?;
    let ok = lang.len() < 32 && lang.chars().all(|c| c.is_ascii_alphanumeric() || "_.@-".contains(c));
    (ok && lang.to_ascii_lowercase().contains("utf")).then_some(lang)
}

type Packages = BTreeMap<String, (String, u64, String)>;

fn rpm_list(root: &Path) -> Result<Packages, String> {
    // The database is read directly: a chroot is not needed to list it
    // The last one is where rpm keeps it in the tests, on other systems
    let places: &[&str] = if cfg!(feature = "testing") { &["usr/lib/sysimage/rpm", "root/.rpmdb"] } else { &["usr/lib/sysimage/rpm"] };
    let db = places.iter().map(|d| root.join(d)).find(|d| d.join("rpmdb.sqlite").exists() || d.join("Packages.db").exists());
    let db = db.ok_or_else(|| format!("no rpm database in {}", root.display()))?;
    let out = command(Path::new("/usr/bin/rpm"))
        .arg("--dbpath")
        .arg(&db)
        .args(["-qa", "--queryformat", "%{NAME}\\t%{VERSION}\\t%{LONGSIZE}\\t%{SUMMARY}\\n"])
        .output()
        .map_err(|e| format!("rpm: {e}"))?;
    if !out.status.success() {
        return Err(format!("rpm: {}", String::from_utf8_lossy(&out.stderr).trim()));
    }
    Ok(stdout_of(&out)
        .lines()
        .filter_map(|l| {
            let mut f = l.splitn(4, '\t');
            let name = f.next()?.to_string();
            let version = f.next()?.to_string();
            let size = f.next()?.parse().unwrap_or(0);
            (name != "gpg-pubkey").then(|| (name, (version, size, f.next().unwrap_or("").to_string())))
        })
        .collect())
}

fn installed(p: &Paths, status: &ozyp_core::Status) -> Result<Vec<Installed>, String> {
    let next = rpm_list(&p.snapshot_root(status.default))?;
    let now = if status.pending { rpm_list(&p.snapshot_root(status.booted))? } else { next.clone() };
    // zypper's list of what it installed only as a dependency
    let auto: HashSet<String> = std::fs::read_to_string(p.auto_installed())
        .unwrap_or_default()
        .lines()
        .filter(|l| !l.starts_with('#') && !l.trim().is_empty())
        .map(|l| l.trim().to_string())
        .collect();
    let names: std::collections::BTreeSet<&String> = next.keys().chain(now.keys()).collect();
    Ok(names
        .into_iter()
        .map(|name| {
            let state = match (now.get(name), next.get(name)) {
                (Some(a), Some(b)) if a.0 != b.0 => InstalledState::Changing,
                (Some(_), Some(_)) => InstalledState::Current,
                (None, _) => InstalledState::Arriving,
                (_, None) => InstalledState::Leaving,
            };
            let (version, size, summary) = next.get(name).or(now.get(name)).cloned().unwrap_or_default();
            Installed {
                by_user: !auto.contains(name),
                essential: essential::level(name),
                name: name.clone(),
                version,
                size,
                summary,
                state,
            }
        })
        .collect())
}
