use cxx_qt_build::{CxxQtBuilder, QmlModule};
fn main() {
    let qt = qt_build_utils::QtBuild::new(vec!["Core".into()])
        .expect("Une installation Qt 6.4 ou supérieure est nécessaire");
    let version = qt.version();
    assert!(
        version.major == 6 && version.minor >= 4,
        "Qt 6.4 minimum requis dans la série Qt 6 ; version trouvée : {version}"
    );
    let builder =
        CxxQtBuilder::new_qml_module(QmlModule::new("Gestalt.Fido2").qml_file("qml/Main.qml"))
            .qt_module("Quick")
            .qt_module("QuickControls2")
            .qrc("assets/identite.qrc")
            .files(["src/pont_qt.rs"]);
    // SAFETY: only strengthens diagnostics; no ABI, lifetime or compiler
    // semantics changed. CXX-Qt marks any cc_builder customization unsafe.
    #[allow(unsafe_code)]
    let builder = unsafe {
        builder.cc_builder(|cc| {
            cc.warnings_into_errors(true);
        })
    };
    builder.build();
}
