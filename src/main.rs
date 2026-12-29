mod bridge;
mod flathub;
mod gamepad;
mod privileged;
mod system;

use cxx_qt_lib::{QGuiApplication, QQmlApplicationEngine, QString, QUrl};

const USAGE: &str = "\
Usage: ozyp [options]

  --handheld         Use the controller layout (full screen).
  --desktop          Use the desktop layout.
  --page <id>        Open a section: search, installed, cart, undo.
  --search <text>    Open the search with that text.
  -h, --help         Show this help.
";

fn main() {
    let mut args = std::env::args().skip(1);
    let mut start = bridge::StartOptions { page: "search".into(), ..Default::default() };
    let mut force_handheld = None;
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--handheld" => force_handheld = Some(true),
            "--desktop" => force_handheld = Some(false),
            "--page" => start.page = args.next().unwrap_or(start.page),
            "--search" => start.query = args.next().unwrap_or_default(),
            "-h" | "--help" => {
                print!("{USAGE}");
                return;
            }
            other => {
                eprintln!("Unknown option: {other}\n\n{USAGE}");
                std::process::exit(2);
            }
        }
    }

    // Controller layout, full screen, on the editions with Game Mode. The
    // app itself is only for the desktop: Game Mode cannot ask for the
    // password.
    let edition = system::Edition::detect(&system::OsRelease::load(), &system::Device::load());
    if system::in_game_mode() {
        eprintln!("ozyp: it only works in desktop mode");
        std::process::exit(1);
    }
    start.handheld = force_handheld.unwrap_or_else(|| edition.has_game_mode());
    start.edition = edition.id();
    let _ = bridge::START.set(start);

    // Our controls draw their own look; Basic keeps popups consistent
    // whatever Qt Quick style the desktop sets.
    if std::env::var_os("QT_QUICK_CONTROLS_STYLE").is_none() {
        // SAFETY: still single-threaded, before Qt starts.
        unsafe { std::env::set_var("QT_QUICK_CONTROLS_STYLE", "Basic") };
    }

    let mut app = QGuiApplication::new();
    if let Some(mut app) = app.as_mut() {
        app.as_mut().set_application_name(&QString::from("ozyp"));
        app.as_mut().set_organization_name(&QString::from("ocelado-linux"));
    }
    bridge::qobject::set_desktop_file_name(&QString::from("ozyp"));
    let translations = std::env::var("OZYP_TRANSLATIONS").unwrap_or_else(|_| "/usr/share/ozyp/translations".into());
    bridge::qobject::install_translation(&QString::from(&translations));
    bridge::qobject::install_pad_key_filter();
    let mut engine = QQmlApplicationEngine::new();
    if let Some(engine) = engine.as_mut() {
        engine.load(&QUrl::from("qrc:/qt/qml/org/ocelado/ozyp/qml/Main.qml"));
    }
    if let Some(app) = app.as_mut() {
        app.exec();
    }
}
