use cxx_qt_build::{CxxQtBuilder, QResource, QResources, QmlFile, QmlModule};
use std::path::PathBuf;

const QML_FILES: &[&str] = &[
    "qml/Main.qml",
    "qml/Badge.qml",
    "qml/Banner.qml",
    "qml/Card.qml",
    "qml/CartPage.qml",
    "qml/CartPanel.qml",
    "qml/ChangeRow.qml",
    "qml/Chip.qml",
    "qml/ConfirmDialog.qml",
    "qml/DetailsPanel.qml",
    "qml/HintBar.qml",
    "qml/Icon.qml",
    "qml/InstalledPage.qml",
    "qml/KeyDialog.qml",
    "qml/LogView.qml",
    "qml/Notice.qml",
    "qml/OButton.qml",
    "qml/PackageRow.qml",
    "qml/PageBase.qml",
    "qml/ProgressCard.qml",
    "qml/SearchField.qml",
    "qml/SearchPage.qml",
    "qml/SectionLabel.qml",
    "qml/Sidebar.qml",
    "qml/TextLine.qml",
    "qml/TopBar.qml",
    "qml/UndoPage.qml",
];

const QML_SINGLETONS: &[&str] = &["qml/Theme.qml", "qml/Icons.qml", "qml/Pages.qml", "qml/Cart.qml", "qml/Texts.qml"];

/// Main.qml is loaded by URL from the `qml/` folder of the module, and QML
/// implicitly imports the types of a file's own folder. Without a qmldir
/// there the singletons would be plain types in that import, so the folder
/// gets its own qmldir (as in ocelado-hello).
fn write_folder_qmldir() -> PathBuf {
    let line = |f: &str, prefix: &str| {
        let file = f.trim_start_matches("qml/");
        format!("{prefix}{} 1.0 {file}\n", file.trim_end_matches(".qml"))
    };
    let mut text: String = QML_SINGLETONS.iter().map(|f| line(f, "singleton ")).collect();
    text.extend(QML_FILES.iter().map(|f| line(f, "")));
    let path = PathBuf::from(std::env::var("OUT_DIR").unwrap()).join("qml-folder-qmldir");
    std::fs::write(&path, text).unwrap();
    path
}

fn main() {
    let folder_qmldir = write_folder_qmldir();
    let files = QML_FILES
        .iter()
        .map(|f| QmlFile::from(*f))
        .chain(QML_SINGLETONS.iter().map(|f| QmlFile::from(*f).singleton(true)));

    CxxQtBuilder::new_qml_module(QmlModule::new("org.ocelado.package").qml_files(files))
        .qt_module("Quick")
        .qrc_resources(["qml/assets/ocelado-logo.svg", "qml/assets/ocelado-logo-small.svg"])
        .qrc_resources(QResources::new().resource(
            QResource::new().file(qt_build_utils::QResourceFile::new(&folder_qmldir).alias("qml/qmldir")),
        ))
        .include_dir("cpp")
        .files(["src/bridge.rs"])
        .build();
}
