//! The `Backend` QObject that the QML interface talks to. Lists travel as
//! JSON strings; anything slow runs on a worker thread.
//!
//! The words shown to the user are all in QML (translatable): from here
//! come data and reasons, not sentences.

use std::pin::Pin;
use std::sync::OnceLock;

use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::QString;
use ozyp_core::errors::{Failure, Reason};
use ozyp_core::plan::{self, Cart, Simulation, Solution};
use ozyp_core::progress::Progress;
use ozyp_core::{Status, search};
use serde_json::{Value, json};

use crate::{flathub, gamepad, privileged};

#[cxx_qt::bridge]
pub mod qobject {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;

        include!("helpers.h");
        /// Wayland app_id and window icon; must match the .desktop file.
        #[rust_name = "set_desktop_file_name"]
        fn setDesktopFileName(name: &QString);
        #[rust_name = "install_translation"]
        fn installTranslation(dir: &QString);
        /// Drops navigation keys that duplicate a gamepad press (Steam's
        /// desktop controller layout turns the d-pad and A/B into keys).
        #[rust_name = "install_pad_key_filter"]
        fn installPadKeyFilter();
        /// False when a navigation key arrived just before: same press.
        #[rust_name = "gamepad_event_allowed"]
        fn gamepadEventAllowed() -> bool;
    }

    #[auto_cxx_name]
    extern "RustQt" {
        #[qobject]
        #[qml_element]
        #[qml_singleton]
        #[qproperty(bool, handheld)]
        #[qproperty(QString, edition_name)]
        #[qproperty(QString, start_page)]
        #[qproperty(QString, start_query)]
        /// Changes waiting for a reboot.
        #[qproperty(bool, pending)]
        /// transactional-update is running for someone else.
        #[qproperty(bool, system_busy)]
        /// Repository data
        #[qproperty(bool, refreshing)]
        #[qproperty(QString, keys_json)]
        /// Why the lists could not be read ({} when they could).
        #[qproperty(QString, problem_json)]
        // Search
        #[qproperty(bool, searching)]
        #[qproperty(QString, searched)]
        #[qproperty(QString, results_json)]
        #[qproperty(QString, details_json)]
        // Installed and snapshots
        #[qproperty(QString, installed_json)]
        #[qproperty(bool, installed_loaded)]
        #[qproperty(QString, snapshots_json)]
        #[qproperty(bool, snapshots_loaded)]
        // Cart
        #[qproperty(bool, simulating)]
        #[qproperty(QString, simulation_json)]
        // Operation in progress and how the last one ended
        #[qproperty(bool, applying)]
        #[qproperty(QString, progress_json)]
        #[qproperty(QString, log)]
        #[qproperty(QString, result_json)]
        #[qproperty(QString, flathub_installing)]
        // Development: screenshot after start-up, gamepad actions before it
        // and a cart to begin with (OZYP_SCREENSHOT, _NAV, _CART)
        #[qproperty(QString, screenshot_path)]
        #[qproperty(QString, dev_nav)]
        #[qproperty(QString, dev_cart)]
        type Backend = super::BackendRust;

        #[qinvokable]
        fn load_status(self: Pin<&mut Backend>);
        #[qinvokable]
        fn check_busy(self: Pin<&mut Backend>);
        #[qinvokable]
        fn refresh_repos(self: Pin<&mut Backend>);
        #[qinvokable]
        fn search(self: Pin<&mut Backend>, query: &QString);
        #[qinvokable]
        fn load_details(self: Pin<&mut Backend>, name: &QString);
        #[qinvokable]
        fn load_installed(self: Pin<&mut Backend>);
        #[qinvokable]
        fn load_snapshots(self: Pin<&mut Backend>);
        /// `cart`: {"install": [...], "remove": [...]}
        #[qinvokable]
        fn simulate(self: Pin<&mut Backend>, cart: &QString);
        /// The cart after choosing a solution of a conflict.
        #[qinvokable]
        fn solve(self: &Backend, cart: &QString, solution: &QString) -> QString;
        #[qinvokable]
        fn apply(self: Pin<&mut Backend>, cart: &QString, plan: &QString, confirmed: bool);
        #[qinvokable]
        fn rollback(self: Pin<&mut Backend>, number: i32);
        #[qinvokable]
        fn discard(self: Pin<&mut Backend>);
        #[qinvokable]
        fn trust_key(self: Pin<&mut Backend>, repo: &QString, fingerprint: &QString);
        #[qinvokable]
        fn clear_result(self: Pin<&mut Backend>);
        #[qinvokable]
        fn install_from_flathub(self: Pin<&mut Backend>, id: &QString);
        /// Saves the log; the file it went to, or empty.
        #[qinvokable]
        fn save_log(self: &Backend) -> QString;
        #[qinvokable]
        fn reboot(self: Pin<&mut Backend>);

        #[qsignal]
        fn gamepad(self: Pin<&mut Backend>, action: QString);
        /// The operation ended; `result_json` says how.
        #[qsignal]
        fn finished(self: Pin<&mut Backend>, ok: bool);
        #[qsignal]
        fn flathub_done(self: Pin<&mut Backend>, id: QString, error: QString);
    }

    impl cxx_qt::Threading for Backend {}
    impl cxx_qt::Initialize for Backend {}
}

/// Options decided in main() before the QML engine starts.
#[derive(Debug, Clone, Default)]
pub struct StartOptions {
    pub handheld: bool,
    pub page: String,
    pub query: String,
    pub edition: &'static str,
}

pub static START: OnceLock<StartOptions> = OnceLock::new();

#[derive(Default)]
pub struct BackendRust {
    handheld: bool,
    edition_name: QString,
    start_page: QString,
    start_query: QString,
    pending: bool,
    system_busy: bool,
    refreshing: bool,
    keys_json: QString,
    problem_json: QString,
    searching: bool,
    searched: QString,
    results_json: QString,
    details_json: QString,
    installed_json: QString,
    installed_loaded: bool,
    snapshots_json: QString,
    snapshots_loaded: bool,
    simulating: bool,
    simulation_json: QString,
    applying: bool,
    progress_json: QString,
    log: QString,
    result_json: QString,
    flathub_installing: QString,
    screenshot_path: QString,
    dev_nav: QString,
    dev_cart: QString,

    /// Latest request of each kind: late answers to older ones are dropped.
    search_id: u64,
    details_id: u64,
    simulation_id: u64,
}

fn qs(s: impl AsRef<str>) -> QString {
    QString::from(s.as_ref())
}

fn to_json<T: serde::Serialize>(value: &T) -> QString {
    qs(serde_json::to_string(value).unwrap_or_else(|_| "{}".into()))
}

fn from_json<T: serde::de::DeserializeOwned + Default>(text: &QString) -> T {
    serde_json::from_str(&text.to_string()).unwrap_or_default()
}

fn cart_args(cart: &Cart) -> Vec<String> {
    let mut args = Vec::new();
    for (flag, names) in [("--install", &cart.install), ("--remove", &cart.remove)] {
        if !names.is_empty() {
            args.push(flag.to_string());
            args.extend(names.iter().cloned());
        }
    }
    args
}

impl cxx_qt::Initialize for qobject::Backend {
    fn initialize(mut self: Pin<&mut Self>) {
        let start = START.get().cloned().unwrap_or_default();
        self.as_mut().set_handheld(start.handheld);
        self.as_mut().set_edition_name(qs(start.edition));
        self.as_mut().set_start_page(qs(&start.page));
        self.as_mut().set_start_query(qs(&start.query));
        for set in [Self::set_keys_json, Self::set_results_json, Self::set_installed_json, Self::set_snapshots_json] {
            set(self.as_mut(), qs("[]"));
        }
        for set in [Self::set_problem_json, Self::set_details_json, Self::set_simulation_json, Self::set_progress_json, Self::set_result_json] {
            set(self.as_mut(), qs("{}"));
        }
        let env = |name: &str| qs(std::env::var(format!("OZYP_{name}")).unwrap_or_default());
        self.as_mut().set_screenshot_path(env("SCREENSHOT"));
        self.as_mut().set_dev_nav(env("NAV"));
        self.as_mut().set_dev_cart(env("CART"));

        self.as_mut().set_system_busy(privileged::system_busy());
        self.as_mut().load_status();
        self.as_mut().refresh_repos();

        let thread = self.qt_thread();
        gamepad::spawn(move |action| {
            if qobject::gamepad_event_allowed() {
                let _ = thread.queue(move |obj| obj.gamepad(QString::from(action)));
            }
        });
    }
}

impl qobject::Backend {
    /// Runs `work` on a worker thread, then `done` on the GUI thread.
    fn spawn<T: Send + 'static>(self: Pin<&mut Self>, work: impl FnOnce() -> T + Send + 'static, done: impl FnOnce(Pin<&mut Self>, T) + Send + 'static) {
        let thread = self.qt_thread();
        std::thread::spawn(move || {
            let result = work();
            let _ = thread.queue(move |obj| done(obj, result));
        });
    }

    fn note(self: Pin<&mut Self>, failure: Option<&Failure>) {
        self.set_problem_json(failure.map_or_else(|| qs("{}"), to_json));
    }

    pub fn load_status(self: Pin<&mut Self>) {
        self.spawn(
            || privileged::query::<Status>(&["status"]),
            |mut obj, result| match result {
                Ok(status) => obj.set_pending(status.pending),
                Err(e) => obj.as_mut().note(Some(&e)),
            },
        );
    }

    pub fn check_busy(mut self: Pin<&mut Self>) {
        let busy = !*self.applying() && privileged::system_busy();
        if busy != *self.system_busy() {
            self.as_mut().set_system_busy(busy);
            if !busy {
                // whatever was running has probably left a new snapshot
                self.reload();
            }
        }
    }

    /// After anything that may have changed the system.
    fn reload(mut self: Pin<&mut Self>) {
        self.as_mut().load_status();
        if *self.installed_loaded() {
            self.as_mut().load_installed();
        }
        if *self.snapshots_loaded() {
            self.as_mut().load_snapshots();
        }
        let searched = self.searched().clone();
        if !searched.is_empty() {
            self.search(&searched);
        }
    }

    pub fn refresh_repos(mut self: Pin<&mut Self>) {
        self.as_mut().set_refreshing(true);
        self.spawn(
            || privileged::query::<Value>(&["refresh"]),
            |mut obj, result| {
                obj.as_mut().set_refreshing(false);
                match result {
                    Ok(v) => {
                        obj.as_mut().set_keys_json(to_json(&v["keys"]));
                        let asks = v["keys"].as_array().is_some_and(|k| !k.is_empty());
                        let error: Option<Failure> = serde_json::from_value(v["error"].clone()).ok();
                        // the key dialog already explains that one
                        obj.as_mut().note(error.as_ref().filter(|e| !(asks && e.reason == Reason::Key)));
                    }
                    Err(e) => obj.as_mut().note(Some(&e)),
                }
                let searched = obj.searched().clone();
                if !searched.is_empty() {
                    obj.search(&searched);
                }
            },
        );
    }

    pub fn search(mut self: Pin<&mut Self>, query: &QString) {
        let query = query.to_string();
        self.as_mut().rust_mut().search_id += 1;
        let id = self.search_id;
        self.as_mut().set_searched(qs(&query));
        if ozyp_core::validate::search_words(&query).is_none() {
            self.as_mut().set_searching(false);
            self.set_results_json(qs("[]"));
            return;
        }
        self.as_mut().set_searching(true);
        self.spawn(
            move || privileged::query::<search::Answer>(&["search", &query]),
            move |mut obj, result| {
                if obj.search_id != id {
                    return;
                }
                obj.as_mut().set_searching(false);
                match result {
                    Ok(answer) => {
                        obj.as_mut().set_results_json(to_json(&answer.found));
                        if answer.error.is_some() {
                            obj.note(answer.error.as_ref());
                        }
                    }
                    Err(e) => {
                        obj.as_mut().set_results_json(qs("[]"));
                        obj.note(Some(&e));
                    }
                }
            },
        );
    }

    pub fn load_details(mut self: Pin<&mut Self>, name: &QString) {
        let name = name.to_string();
        self.as_mut().rust_mut().details_id += 1;
        let id = self.details_id;
        self.as_mut().set_details_json(qs("{}"));
        if name.is_empty() {
            return;
        }
        // First the description, then Flathub: its list needs the network
        let thread = self.qt_thread();
        std::thread::spawn(move || {
            let Ok(details) = privileged::query::<search::Details>(&["info", &name]) else { return };
            let mut value = json!({ "name": name, "description": details.description, "size": details.size, "flathub": "", "flathubInstalled": false });
            let show = |value: &Value| {
                let text = value.to_string();
                let _ = thread.queue(move |obj| {
                    if obj.details_id == id {
                        obj.set_details_json(qs(text));
                    }
                });
            };
            show(&value);
            if let Some(app) = flathub::find(&details.app_ids) {
                value["flathubInstalled"] = flathub::installed(&app).into();
                value["flathub"] = app.into();
                show(&value);
            }
        });
    }

    pub fn load_installed(self: Pin<&mut Self>) {
        self.spawn(
            || privileged::query::<Vec<ozyp_core::Installed>>(&["installed"]),
            |mut obj, result| match result {
                Ok(list) => {
                    obj.as_mut().set_installed_json(to_json(&list));
                    obj.set_installed_loaded(true);
                }
                Err(e) => obj.note(Some(&e)),
            },
        );
    }

    pub fn load_snapshots(self: Pin<&mut Self>) {
        self.spawn(
            || privileged::query::<Vec<ozyp_core::snapshots::Snapshot>>(&["snapshots"]),
            |mut obj, result| match result {
                Ok(list) => {
                    obj.as_mut().set_snapshots_json(to_json(&list));
                    obj.set_snapshots_loaded(true);
                }
                Err(e) => obj.note(Some(&e)),
            },
        );
    }

    pub fn simulate(mut self: Pin<&mut Self>, cart: &QString) {
        let cart: Cart = from_json(cart);
        self.as_mut().rust_mut().simulation_id += 1;
        let id = self.simulation_id;
        self.as_mut().set_simulation_json(qs("{}"));
        self.as_mut().set_simulating(!cart.is_empty());
        if cart.is_empty() {
            return;
        }
        self.spawn(
            move || {
                let args = cart_args(&cart);
                let args: Vec<&str> = std::iter::once("simulate").chain(args.iter().map(String::as_str)).collect();
                privileged::query::<Simulation>(&args).unwrap_or_else(|error| Simulation::Error { error })
            },
            move |mut obj, simulation| {
                if obj.simulation_id == id {
                    obj.as_mut().set_simulating(false);
                    obj.set_simulation_json(to_json(&simulation));
                }
            },
        );
    }

    pub fn solve(&self, cart: &QString, solution: &QString) -> QString {
        let cart: Cart = from_json(cart);
        match serde_json::from_str::<Solution>(&solution.to_string()) {
            Ok(s) if s.supported => to_json(&plan::apply_solution(&cart, &s)),
            _ => to_json(&cart),
        }
    }

    /// Runs a change with live log and progress. `what` tells QML which
    /// kind of operation ended.
    fn change(mut self: Pin<&mut Self>, what: &'static str, args: Vec<String>) {
        if *self.applying() {
            return;
        }
        self.as_mut().set_applying(true);
        self.as_mut().set_log(QString::default());
        self.as_mut().set_result_json(qs("{}"));
        self.as_mut().set_progress_json(to_json(&Progress::default()));
        let thread = self.qt_thread();
        std::thread::spawn(move || {
            let mut progress = Progress::default();
            let result = privileged::change(&args, |line| {
                let changed = progress.feed(line).then(|| progress.clone());
                let line = line.to_string();
                let _ = thread.queue(move |mut obj| {
                    let mut log = obj.log().clone();
                    log.append(&qs(line + "\n"));
                    obj.as_mut().set_log(log);
                    if let Some(p) = changed {
                        obj.set_progress_json(to_json(&p));
                    }
                });
            });
            let _ = thread.queue(move |mut obj| {
                let value = match &result {
                    Ok(()) => json!({ "ok": true, "what": what }),
                    Err(e) => json!({ "ok": false, "what": what, "reason": e.reason, "detail": e.detail }),
                };
                obj.as_mut().set_result_json(qs(value.to_string()));
                obj.as_mut().set_applying(false);
                obj.as_mut().finished(result.is_ok());
                obj.reload();
            });
        });
    }

    pub fn apply(self: Pin<&mut Self>, cart: &QString, plan: &QString, confirmed: bool) {
        let cart: Cart = from_json(cart);
        let mut args = vec!["apply".to_string(), "--plan".into(), plan.to_string()];
        if confirmed {
            args.push("--confirmed".into());
        }
        args.extend(cart_args(&cart));
        self.change("apply", args);
    }

    pub fn rollback(self: Pin<&mut Self>, number: i32) {
        self.change("rollback", vec!["rollback".into(), number.to_string()]);
    }

    pub fn discard(self: Pin<&mut Self>) {
        self.change("discard", vec!["discard".into()]);
    }

    pub fn trust_key(self: Pin<&mut Self>, repo: &QString, fingerprint: &QString) {
        self.change("key", vec!["trust-key".into(), repo.to_string(), fingerprint.to_string()]);
    }

    pub fn clear_result(self: Pin<&mut Self>) {
        self.set_result_json(qs("{}"));
    }

    pub fn install_from_flathub(mut self: Pin<&mut Self>, id: &QString) {
        if !self.flathub_installing().is_empty() {
            return;
        }
        self.as_mut().set_flathub_installing(id.clone());
        let id = id.to_string();
        self.spawn(
            move || (flathub::install(&id).err().unwrap_or_default(), id),
            |mut obj, (error, id)| {
                obj.as_mut().set_flathub_installing(QString::default());
                obj.flathub_done(qs(id), qs(error));
            },
        );
    }

    pub fn save_log(&self) -> QString {
        let output = |cmd: &str, arg: &str| {
            let out = std::process::Command::new(cmd).arg(arg).output().ok()?;
            Some(String::from_utf8_lossy(&out.stdout).trim().to_string()).filter(|s| !s.is_empty())
        };
        let dir = output("xdg-user-dir", "DOWNLOAD").or_else(|| std::env::var("HOME").ok());
        let Some(dir) = dir else { return QString::default() };
        let time = output("date", "+%Y%m%d-%H%M%S").unwrap_or_default();
        let file = format!("{dir}/ozyp-{time}.log");
        match std::fs::write(&file, self.log().to_string()) {
            Ok(()) => qs(file),
            Err(_) => QString::default(),
        }
    }

    pub fn reboot(self: Pin<&mut Self>) {
        // Without root: logind lets the user at the device restart it
        if let Err(e) = std::process::Command::new("systemctl").arg("reboot").spawn() {
            eprintln!("systemctl: {e}");
        }
    }
}
