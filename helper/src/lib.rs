//! Shared by the two root helpers. Commands run directly, never through a
//! shell, with a clean environment and absolute system paths.

use ocelado_package_core::plan::{Cart, Simulation};
use ocelado_package_core::{Status, plan, snapshots, validate};
use std::ffi::CString;
use std::fs;
use std::os::unix::ffi::OsStrExt;
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, ExitCode, Output, Stdio};

/// Where things are. Fixed, except in test builds (feature `testing`).
pub struct Paths {
    pub ocelado_update: PathBuf,
    pub transactional_update: PathBuf,
    pub zypper: PathBuf,
    pub snapper: PathBuf,
    pub snapshots: PathBuf,
    /// Written by transactional-update while it runs.
    pub update_lock: PathBuf,
    /// zypper's downloaded repository data, shared with the system.
    pub raw_cache: PathBuf,
    /// Our own: the solver cache also holds the installed packages, and
    /// ours can be those of another snapshot than the system's.
    pub cache: PathBuf,
    pub state: PathBuf,
    pub run: PathBuf,
}

fn path(var: &str, default: &str) -> PathBuf {
    #[cfg(feature = "testing")]
    if let Some(p) = std::env::var_os(format!("OCELADO_PACKAGE_{var}")) {
        return p.into();
    }
    let _ = var;
    default.into()
}

impl Paths {
    pub fn get() -> Self {
        Paths {
            ocelado_update: path("UPDATE", "/usr/bin/ocelado-update"),
            transactional_update: path("TU", "/usr/sbin/transactional-update"),
            zypper: path("ZYPPER", "/usr/bin/zypper"),
            snapper: path("SNAPPER", "/usr/bin/snapper"),
            snapshots: path("SNAPSHOTS", "/.snapshots"),
            update_lock: path("LOCK", "/run/transactional-update.pid"),
            raw_cache: path("RAW", "/var/cache/zypp/raw"),
            cache: path("CACHE", "/var/cache/ocelado-package"),
            state: path("STATE", "/var/lib/ocelado-package"),
            run: path("RUN", "/run/ocelado-package"),
        }
    }

    /// Root of the snapshot that starts at the next boot. Everything is
    /// read there, so that changes waiting for a reboot count.
    pub fn next_root(&self, status: &Status) -> PathBuf {
        self.snapshot_root(status.default)
    }

    pub fn snapshot_root(&self, number: u64) -> PathBuf {
        self.snapshots.join(number.to_string()).join("snapshot")
    }

    /// zypper's record of packages installed only as dependencies. /var is
    /// shared by all snapshots.
    pub fn auto_installed(&self) -> PathBuf {
        path("AUTO", "/var/lib/zypp/AutoInstalled")
    }

    pub fn history(&self) -> PathBuf {
        self.state.join("history.jsonl")
    }
}

/// A command with a known environment and no input.
pub fn command(program: &Path) -> Command {
    let mut c = Command::new(program);
    c.env_clear()
        .env("PATH", "/usr/sbin:/usr/bin:/sbin:/bin")
        .env("HOME", "/root")
        .env("LC_ALL", "C.UTF-8")
        .stdin(Stdio::null());
    #[cfg(feature = "testing")]
    if let Some(p) = std::env::var_os("OCELADO_PACKAGE_PATH") {
        c.env("PATH", p);
    }
    #[cfg(feature = "testing")]
    for (k, v) in std::env::vars_os().filter(|(k, _)| k.as_bytes().starts_with(b"OCELADO_PACKAGE_")) {
        c.env(k, v);
    }
    c
}

pub fn stdout_of(out: &Output) -> String {
    String::from_utf8_lossy(&out.stdout).into_owned()
}

fn run(program: &str, args: &[&str]) -> Result<String, String> {
    let out = command(Path::new(program)).args(args).output().map_err(|e| format!("{program}: {e}"))?;
    if out.status.success() { Ok(stdout_of(&out)) } else { Err(format!("{program}: {}", String::from_utf8_lossy(&out.stderr).trim())) }
}

/// ".../.snapshots/42/snapshot" → 42
fn snapshot_id(text: &str) -> Option<u64> {
    text.lines().next()?.split_once(".snapshots/")?.1.split_once("/snapshot")?.0.parse().ok()
}

/// (booted, next) in the tests, where there is no btrfs.
fn fake_ids() -> Option<(u64, u64)> {
    #[cfg(feature = "testing")]
    if let Some(text) = std::env::var_os("OCELADO_PACKAGE_IDS").and_then(|f| fs::read_to_string(f).ok()) {
        let (a, b) = text.trim().split_once(',')?;
        return Some((a.parse().ok()?, b.parse().ok()?));
    }
    None
}

pub fn status(p: &Paths) -> Result<Status, String> {
    let (booted, default) = match fake_ids() {
        Some(ids) => ids,
        None => {
            // same way ocelado-update reads them
            let booted = run(
                "/usr/bin/findmnt",
                &["--target", "/", "--raw", "--noheadings", "--output", "FSROOT", "--first-only", "--direction", "backward", "--types", "btrfs"],
            )?;
            let default = run("/usr/sbin/btrfs", &["subvolume", "get-default", "/"])?;
            match (snapshot_id(&booted), snapshot_id(&default)) {
                (Some(b), Some(d)) => (b, d),
                _ => return Err("the root file system is not a snapper snapshot".into()),
            }
        }
    };
    Ok(Status { booted, default, pending: booted != default, busy: update_running(p) })
}

/// transactional-update leaves its PID in the lock file and may leave the
/// file behind if it is killed.
pub fn update_running(p: &Paths) -> bool {
    fs::read_to_string(&p.update_lock)
        .ok()
        .and_then(|s| s.lines().next()?.trim().parse::<i32>().ok())
        // SAFETY: signal 0 only checks that the process exists
        .is_some_and(|pid| pid > 0 && unsafe { libc::kill(pid, 0) } == 0)
}

/// Gives the command, and nobody else, an empty writable /var inside
/// `root`. Snapshots are read-only and their /var is an empty folder (the
/// real one is a separate subvolume), and zypper insists on creating
/// var/cache/zypp there. It is a tmpfs in a mount namespace of its own: it
/// disappears with the command. ocelado-update must never run like this.
fn private_var(c: &mut Command, root: &Path) -> Result<(), String> {
    let var = CString::new(root.join("var").as_os_str().as_bytes()).map_err(|e| e.to_string())?;
    // SAFETY: between fork and exec it only makes system calls, with
    // strings prepared beforehand
    unsafe {
        c.pre_exec(move || {
            let check = |r: i32| if r == 0 { Ok(()) } else { Err(std::io::Error::last_os_error()) };
            check(libc::unshare(libc::CLONE_NEWNS))?;
            check(libc::mount(c"none".as_ptr(), c"/".as_ptr(), std::ptr::null(), libc::MS_REC | libc::MS_PRIVATE, std::ptr::null()))?;
            check(libc::mount(c"tmpfs".as_ptr(), var.as_ptr(), c"tmpfs".as_ptr(), libc::MS_NOSUID | libc::MS_NODEV, c"mode=0755".as_ptr().cast()))
        });
    }
    Ok(())
}

/// zypper reading the next snapshot. With another root it works on
/// transactional systems, and with its own lock and caches it neither
/// writes to the (read-only) snapshot nor waits for the system's zypper,
/// only for our own refresh.
pub fn zypper(p: &Paths, root: &Path) -> Result<Command, String> {
    let lock = p.run.join("zypp");
    for dir in [lock.join("run"), p.cache.clone(), p.raw_cache.clone()] {
        fs::create_dir_all(&dir).map_err(|e| format!("{}: {e}", dir.display()))?;
    }
    let mut c = command(&p.zypper);
    c.env("ZYPP_LOCKFILE_ROOT", &lock).env("ZYPP_LOCK_TIMEOUT", "120");
    private_var(&mut c, root)?;
    c.arg("--xmlout").arg("--root").arg(root);
    c.arg("--raw-cache-dir").arg(&p.raw_cache);
    c.arg("--solv-cache-dir").arg(p.cache.join("solv"));
    c.arg("--pkg-cache-dir").arg(p.cache.join("packages"));
    #[cfg(feature = "testing")]
    if std::env::var_os("OCELADO_PACKAGE_NOGPG").is_some() {
        c.arg("--no-gpg-checks");
    }
    Ok(c)
}

/// Free bytes in the file system of `path`.
pub fn free_space(path: &Path) -> u64 {
    let Ok(c) = CString::new(path.as_os_str().as_bytes()) else { return 0 };
    // SAFETY: statvfs fills the zeroed struct; it is only read on success
    unsafe {
        let mut s: libc::statvfs = std::mem::zeroed();
        if libc::statvfs(c.as_ptr(), &mut s) == 0 { s.f_bavail * s.f_frsize } else { 0 }
    }
}

/// Works out what applying the cart would do, changing nothing.
pub fn simulate(p: &Paths, status: &Status, cart: &Cart) -> Result<(Simulation, String), String> {
    let root = p.next_root(status);
    let out = zypper(p, &root)?
        // the same options ocelado-update and transactional-update add
        .args(["--no-refresh", "install", "-y", "--auto-agree-with-product-licenses", "--dry-run", "--no-recommends"])
        .args(cart.zypper_args())
        .output()
        .map_err(|e| format!("zypper: {e}"))?;
    let text = stdout_of(&out);
    let code = out.status.code().unwrap_or(-1);
    let mut simulation = plan::parse(&text, code, cart, free_space(&root));
    if let Simulation::Plan { plan, .. } = &mut simulation {
        let names = repo_names(&root);
        for change in &mut plan.changes {
            if let Some((_, name)) = names.iter().find(|(alias, _)| *alias == change.repo) {
                change.repo = name.clone();
            }
        }
    }
    Ok((simulation, text))
}

/// (alias, name) of the repositories: the dry run gives the alias and the
/// search the name.
fn repo_names(root: &Path) -> Vec<(String, String)> {
    let mut out = Vec::new();
    for entry in fs::read_dir(root.join("etc/zypp/repos.d")).into_iter().flatten().flatten() {
        let mut alias = String::new();
        for line in fs::read_to_string(entry.path()).unwrap_or_default().lines().map(str::trim) {
            if let Some(a) = line.strip_prefix('[').and_then(|l| l.strip_suffix(']')) {
                alias = a.to_string();
            } else if let Some(("name", name)) = line.split_once('=').map(|(k, v)| (k.trim(), v.trim())) {
                out.push((alias.clone(), name.to_string()));
            }
        }
    }
    out
}

/// `--install a b --remove c`; every name is checked.
pub fn parse_cart(args: &[String]) -> Result<Cart, String> {
    let mut cart = Cart::default();
    let mut list: Option<&mut Vec<String>> = None;
    for a in args {
        match a.as_str() {
            "--install" => list = Some(&mut cart.install),
            "--remove" => list = Some(&mut cart.remove),
            name if validate::package_name(name) => list.as_mut().ok_or("missing --install or --remove")?.push(name.into()),
            other => return Err(format!("not a package name: {other:?}")),
        }
    }
    if cart.is_empty() {
        return Err("nothing to do".into());
    }
    if cart.install.len() + cart.remove.len() > 500 {
        return Err("too many packages".into());
    }
    if let Some(n) = cart.install.iter().find(|n| cart.remove.contains(n)) {
        return Err(format!("{n} is both to install and to remove"));
    }
    Ok(cart)
}

pub fn list_snapshots(p: &Paths) -> Result<Vec<snapshots::Snapshot>, String> {
    let out = command(&p.snapper)
        .args(["--no-dbus", "--jsonout", "list", "--columns", "number,date,description,cleanup,userdata,active,default"])
        .output()
        .map_err(|e| format!("snapper: {e}"))?;
    if !out.status.success() {
        return Err(format!("snapper: {}", String::from_utf8_lossy(&out.stderr).trim()));
    }
    let history = snapshots::parse_history(&fs::read_to_string(p.history()).unwrap_or_default());
    Ok(snapshots::parse(&stdout_of(&out), &history))
}

pub fn require_root() -> Result<(), String> {
    #[cfg(feature = "testing")]
    if std::env::var_os("OCELADO_PACKAGE_ANYUSER").is_some() {
        return Ok(());
    }
    // SAFETY: no preconditions
    if unsafe { libc::geteuid() } == 0 { Ok(()) } else { Err("must run as root (pkexec)".into()) }
}

/// Prints a value as JSON.
pub fn print<T: serde::Serialize>(value: &T) -> Result<(), String> {
    println!("{}", serde_json::to_string(value).map_err(|e| e.to_string())?);
    Ok(())
}

pub fn fail(name: &str, message: &str) -> ExitCode {
    eprintln!("{name}: {message}");
    ExitCode::from(2)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn args(s: &str) -> Vec<String> {
        s.split_whitespace().map(str::to_string).collect()
    }

    #[test]
    fn carts() {
        let c = parse_cart(&args("--install a b --remove c")).unwrap();
        assert_eq!((c.install.len(), c.remove.as_slice()), (2, ["c".to_string()].as_slice()));
        for bad in ["", "--install", "a", "--install --root", "--install a;b", "--install -x", "--install a --remove a", "--force --install a"] {
            assert!(parse_cart(&args(bad)).is_err(), "{bad}");
        }
    }

    #[test]
    fn ids() {
        assert_eq!(snapshot_id("/@/.snapshots/42/snapshot\n"), Some(42));
        assert_eq!(snapshot_id("ID 300 gen 5 top level 266 path @/.snapshots/7/snapshot"), Some(7));
        assert_eq!(snapshot_id("/"), None);
    }
}
