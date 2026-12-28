mod bridge;
mod flathub;
mod gamepad;
mod privileged;
mod system;

use cxx_qt_lib::{QGuiApplication, QQmlApplicationEngine, QString, QUrl};

const USAGE: &str = "\
Uso: ocelado-package [opciones]

  --handheld         Fuerza la interfaz para mando (pantalla completa).
  --desktop          Fuerza la interfaz de escritorio.
  --page <id>        Abre una sección: search, installed, cart, undo.
  --search <texto>   Abre la búsqueda con ese texto.
  -h, --help         Muestra esta ayuda.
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
                eprintln!("Opción desconocida: {other}\n\n{USAGE}");
                std::process::exit(2);
            }
        }
    }

    // Controller layout, full screen, on the editions with Game Mode. The
    // app itself is only for the desktop: Game Mode cannot ask for the
    // password.
    let edition = system::Edition::detect(&system::OsRelease::load(), &system::Device::load());
    if system::in_game_mode() {
        eprintln!("ocelado-package: solo funciona en el modo escritorio");
        std::process::exit(1);
    }
    start.handheld = force_handheld.unwrap_or_else(|| edition.has_game_mode());
    start.edition = edition.display_name();
    let _ = bridge::START.set(start);

    // Our controls draw their own look; Basic keeps popups consistent
    // whatever Qt Quick style the desktop sets.
    if std::env::var_os("QT_QUICK_CONTROLS_STYLE").is_none() {
        // SAFETY: still single-threaded, before Qt starts.
        unsafe { std::env::set_var("QT_QUICK_CONTROLS_STYLE", "Basic") };
    }

    let mut app = QGuiApplication::new();
    if let Some(mut app) = app.as_mut() {
        app.as_mut().set_application_name(&QString::from("ocelado-package"));
        app.as_mut().set_organization_name(&QString::from("ocelado-linux"));
    }
    bridge::qobject::set_desktop_file_name(&QString::from("ocelado-package"));
    bridge::qobject::install_translation(&QString::from("/usr/share/ocelado-package/translations"));
    bridge::qobject::install_pad_key_filter();
    let mut engine = QQmlApplicationEngine::new();
    if let Some(engine) = engine.as_mut() {
        engine.load(&QUrl::from("qrc:/qt/qml/org/ocelado/package/qml/Main.qml"));
    }
    if let Some(app) = app.as_mut() {
        app.exec();
    }
}
