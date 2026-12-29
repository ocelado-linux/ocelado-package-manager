//! Changes to the system. Runs as root through pkexec and asks for the
//! password (polkit action org.ocelado.package.manage). Only these:
//!
//!   apply --plan ID [--confirmed] --install NAME... --remove NAME...
//!   rollback NUMBER                 start that snapshot from the next boot
//!   discard                         forget the changes waiting for a reboot
//!   trust-key ALIAS FINGERPRINT     trust the key of a repository
//!
//! Packages are always changed with ocelado-update. The plan is worked out
//! again here, as root: it must be the one the user saw, and it can never
//! remove what the system needs to boot or update.

use ocelado_package_core::errors::exit;
use ocelado_package_core::plan::{Cart, Kind, Plan, Simulation};
use ocelado_package_core::snapshots::Entry;
use ocelado_package_core::{Status, validate};
use ocelado_package_helper::*;
use std::fs::{self, File};
use std::io::{BufRead, BufReader, Write};
use std::os::fd::AsRawFd;
use std::path::Path;
use std::process::{Command, ExitCode, Stdio};

type Stop = (i32, String);

fn main() -> ExitCode {
    // The interface may be closed half way: the operation goes on
    // SAFETY: called before any thread starts
    unsafe { libc::signal(libc::SIGPIPE, libc::SIG_IGN) };
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err((code, message)) => {
            let _ = writeln!(std::io::stderr(), "{message}");
            ExitCode::from(code.clamp(1, 125) as u8)
        }
    }
}

fn usage(e: impl Into<String>) -> Stop {
    (2, e.into())
}

fn run() -> Result<(), Stop> {
    require_root().map_err(usage)?;
    let args: Vec<String> = std::env::args().skip(1).collect();
    let (cmd, rest) = args.split_first().ok_or_else(|| usage("missing command"))?;
    let p = Paths::get();
    match (cmd.as_str(), rest) {
        ("apply", rest) => {
            let [flag, plan, rest @ ..] = rest else { return Err(usage("missing --plan")) };
            if flag != "--plan" {
                return Err(usage("missing --plan"));
            }
            let (confirmed, rest) = match rest {
                [c, rest @ ..] if c == "--confirmed" => (true, rest),
                rest => (false, rest),
            };
            let cart = parse_cart(rest).map_err(usage)?;
            let (_lock, status) = begin(&p)?;
            apply(&p, &status, &cart, plan, confirmed)
        }
        ("rollback", [number]) => {
            let number: u64 = number.parse().map_err(|_| usage("not a snapshot number"))?;
            let (_lock, _) = begin(&p)?;
            let known = list_snapshots(&p).map_err(usage)?;
            if !known.iter().any(|s| s.number == number) {
                return Err(usage(format!("snapshot {number} is not in the list")));
            }
            rollback(&p, number)
        }
        ("discard", []) => {
            let (_lock, status) = begin(&p)?;
            if status.pending { rollback(&p, status.booted) } else { Ok(()) }
        }
        ("trust-key", [alias, fingerprint]) => {
            if !validate::repo_alias(alias) {
                return Err(usage("not a repository"));
            }
            let fingerprint = validate::fingerprint(fingerprint).ok_or_else(|| usage("not a full fingerprint"))?;
            let (_lock, status) = begin(&p)?;
            trust_key(&p, &status, alias, &fingerprint)
        }
        _ => Err(usage("unknown command")),
    }
}

/// One operation at a time. ocelado-update has its own lock and leaves with
/// exit code 75 when another one is running; looking at
/// transactional-update's lock first tells the user before working out the
/// plan again, and also covers a transactional-update started without
/// ocelado-update, and `rollback`, which does not go through it.
fn begin(p: &Paths) -> Result<(File, Status), Stop> {
    fs::create_dir_all(&p.run).map_err(|e| usage(e.to_string()))?;
    let lock = File::create(p.run.join("lock")).map_err(|e| usage(e.to_string()))?;
    // SAFETY: valid descriptor, owned by `lock`
    if unsafe { libc::flock(lock.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) } != 0 {
        return Err((exit::BUSY, "another operation is running".into()));
    }
    let status = status(p).map_err(usage)?;
    if status.busy {
        return Err((exit::BUSY, "transactional-update is running".into()));
    }
    Ok((lock, status))
}

/// Runs a command passing its output on line by line, as it comes.
fn stream(command: &mut Command) -> Result<i32, Stop> {
    let name = command.get_program().to_string_lossy().into_owned();
    let (reader, writer) = std::io::pipe().map_err(|e| usage(e.to_string()))?;
    let errors = writer.try_clone().map_err(|e| usage(e.to_string()))?;
    let mut child = command.stdout(writer).stderr(errors).spawn().map_err(|e| usage(format!("{name}: {e}")))?;
    // Drops our copies of the writing end, or the loop would never finish
    command.stdout(Stdio::null()).stderr(Stdio::null());
    let mut reader = BufReader::new(reader);
    let mut line = Vec::new();
    while reader.read_until(b'\n', &mut line).unwrap_or(0) > 0 {
        let mut out = std::io::stdout();
        let _ = out.write_all(&line).and_then(|_| out.flush());
        line.clear();
    }
    let status = child.wait().map_err(|e| usage(e.to_string()))?;
    Ok(status.code().unwrap_or(1))
}

fn apply(p: &Paths, status: &Status, cart: &Cart, seen: &str, confirmed: bool) -> Result<(), Stop> {
    let (simulation, output) = simulate(p, status, cart).map_err(usage)?;
    let plan = match simulation {
        Simulation::Plan { plan, id, blocked, confirm, needed, free } => {
            if !blocked.is_empty() {
                return Err((exit::BLOCKED, format!("would remove {}", blocked.join(", "))));
            }
            if id != seen {
                return Err((exit::PLAN_CHANGED, "the changes are not the ones shown".into()));
            }
            if !confirm.is_empty() && !confirmed {
                return Err((exit::BLOCKED, format!("needs confirmation: {}", confirm.join(", "))));
            }
            if free < needed {
                return Err((exit::SPACE, format!("{needed} bytes needed, {free} free")));
            }
            plan
        }
        Simulation::Nothing => return Err((exit::PLAN_CHANGED, "nothing to do".into())),
        Simulation::Conflict { .. } | Simulation::NotFound { .. } => return Err((exit::DEPENDENCIES, output)),
        Simulation::Error { error } => return Err((4, format!("{}\n{output}", error.detail))),
    };

    let code = stream(command(&p.ocelado_update).args(["--non-interactive", "pkg", "install"]).args(cart.zypper_args()))?;
    if code != 0 {
        return Err((code, format!("ocelado-update: exit code {code}")));
    }
    let after = ocelado_package_helper::status(p).map_err(usage)?;
    if after.default == status.default {
        return Err((exit::DISCARDED, "there is no new snapshot".into()));
    }
    // Only for the "Undo" list: failing here does not undo anything
    if let Err(e) = remember(p, after.default, &plan) {
        eprintln!("history: {e}");
    }
    Ok(())
}

fn remember(p: &Paths, snapshot: u64, plan: &Plan) -> std::io::Result<()> {
    let chosen = |kinds: &[Kind]| plan.changes.iter().filter(|c| c.chosen && kinds.contains(&c.kind)).map(|c| c.name.clone()).collect();
    let entry = Entry {
        snapshot,
        installed: chosen(&[Kind::Install, Kind::Upgrade, Kind::Downgrade, Kind::Replace]),
        removed: chosen(&[Kind::Remove]),
    };
    fs::create_dir_all(&p.state)?;
    let mut lines: Vec<String> = fs::read_to_string(p.history()).unwrap_or_default().lines().map(str::to_string).collect();
    lines.push(serde_json::to_string(&entry)?);
    let keep = lines.len().saturating_sub(200);
    let new = p.state.join("history.new");
    fs::write(&new, lines[keep..].join("\n") + "\n")?;
    fs::rename(new, p.history())
}

fn rollback(p: &Paths, number: u64) -> Result<(), Stop> {
    match stream(command(&p.transactional_update).arg("rollback").arg(number.to_string()))? {
        0 => Ok(()),
        code => Err((code, format!("transactional-update rollback: exit code {code}"))),
    }
}

/// Trusts a key only if it is the one with the fingerprint the user saw.
/// The trusted keys live in the rpm database, inside the snapshot, so
/// importing one makes a new snapshot like any other change.
fn trust_key(p: &Paths, status: &Status, alias: &str, fingerprint: &str) -> Result<(), Stop> {
    let url = key_url(&p.next_root(status), alias).ok_or((exit::KEY, format!("{alias} does not say where its key is")))?;
    // /var/cache is visible from inside the new snapshot
    let dir = p.cache.join("key");
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).map_err(|e| usage(e.to_string()))?;
    let file = dir.join("key.asc");
    let result = download(&url, &file).and_then(|_| {
        let found = key_fingerprints(&file, &dir)?;
        if found != [fingerprint] {
            return Err((exit::KEY, format!("{url} has another key: {}", found.join(", "))));
        }
        match stream(command(&p.ocelado_update).args(["--non-interactive", "run", "rpm", "--import"]).arg(&file))? {
            0 => Ok(()),
            code => Err((code, format!("ocelado-update: exit code {code}"))),
        }
    });
    let _ = fs::remove_dir_all(&dir);
    result
}

/// `gpgkey` of a repository, or the key next to its data. zypper names
/// repositories by `name=` when it asks about a key, so both that and the
/// [alias] are accepted. Only https and without variables: anything else is
/// done by hand.
fn key_url(root: &Path, repo: &str) -> Option<String> {
    for entry in fs::read_dir(root.join("etc/zypp/repos.d")).ok()?.flatten() {
        if entry.path().extension().is_none_or(|e| e != "repo") {
            continue;
        }
        let text = fs::read_to_string(entry.path()).unwrap_or_default();
        for section in text.split("\n[").map(|s| s.trim_start().trim_start_matches('[')) {
            let Some((alias, body)) = section.split_once(']') else { continue };
            let get = |key: &str| {
                body.lines().filter_map(|l| l.split_once('=')).find(|(k, _)| k.trim() == key).map(|(_, v)| v.trim().to_string())
            };
            if alias != repo && get("name").as_deref() != Some(repo) {
                continue;
            }
            let url = get("gpgkey")
                .and_then(|v| v.split_whitespace().next().map(str::to_string))
                .or_else(|| get("baseurl").map(|v| format!("{}/repodata/repomd.xml.key", v.trim_end_matches('/'))))?;
            let url = url.replacen("http://download.opensuse.org/", "https://download.opensuse.org/", 1);
            return Some(url).filter(|u| u.starts_with("https://") && !u.contains('$'));
        }
    }
    None
}

fn download(url: &str, file: &Path) -> Result<(), Stop> {
    let code = stream(
        command(Path::new("/usr/bin/curl"))
            .args(["--proto", "=https", "--proto-redir", "=https", "-fsSL", "--max-time", "60", "--max-filesize", "1000000", "-o"])
            .arg(file)
            .args(["--", url]),
    )?;
    if code == 0 { Ok(()) } else { Err((4, format!("failed to download {url} (curl {code})"))) }
}

/// Fingerprints of the primary keys in a file.
fn key_fingerprints(file: &Path, home: &Path) -> Result<Vec<String>, Stop> {
    let out = command(Path::new("/usr/bin/gpg"))
        .arg("--homedir")
        .arg(home)
        .args(["--batch", "--with-colons", "--show-keys"])
        .arg(file)
        .output()
        .map_err(|e| usage(format!("gpg: {e}")))?;
    let mut found = Vec::new();
    let mut primary = false;
    for line in stdout_of(&out).lines() {
        let fields: Vec<&str> = line.split(':').collect();
        match fields[0] {
            "pub" => primary = true,
            "sub" => primary = false,
            "fpr" if primary => {
                found.extend(fields.get(9).map(|f| f.to_string()));
                primary = false;
            }
            _ => {}
        }
    }
    Ok(found)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn key_urls() {
        let root = std::env::temp_dir().join(format!("ocelado-package-keys-{}", std::process::id()));
        let dir = root.join("etc/zypp/repos.d");
        fs::create_dir_all(&dir).unwrap();
        fs::write(dir.join("a.repo"), "[games]\nname=openSUSE Games\nbaseurl=https://x.org/games/\ngpgkey=https://x.org/k.key\n[plain]\nbaseurl=https://x.org/p/\n[bad]\nbaseurl=http://x.org/p/\n[var]\nbaseurl=https://x.org/$releasever/\n").unwrap();
        assert_eq!(key_url(&root, "games").as_deref(), Some("https://x.org/k.key"));
        assert_eq!(key_url(&root, "openSUSE Games").as_deref(), Some("https://x.org/k.key"));
        assert_eq!(key_url(&root, "plain").as_deref(), Some("https://x.org/p/repodata/repomd.xml.key"));
        assert_eq!(key_url(&root, "bad"), None);
        assert_eq!(key_url(&root, "var"), None);
        assert_eq!(key_url(&root, "none"), None);
        fs::remove_dir_all(&root).unwrap();
    }
}
