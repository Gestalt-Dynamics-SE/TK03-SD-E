mod controleur_qt;
mod interface_graphique;
// Exception native bornée : déclarations/génération CXX-Qt uniquement.
#[allow(unsafe_code)]
mod pont_qt;

use cxx_qt::casting::Upcast;
use cxx_qt_lib::{QGuiApplication, QQmlApplicationEngine, QQmlEngine, QUrl};
use std::process::ExitCode;

fn main() -> ExitCode {
    if std::env::args().skip(1).any(|arg| arg != "--smoke-test") {
        eprintln!("Argument inconnu. Usage : gestalt-fido2 [--smoke-test]");
        return ExitCode::from(2);
    }
    if std::env::args().any(|arg| arg == "--smoke-test") {
        std::thread::spawn(|| {
            std::thread::sleep(std::time::Duration::from_secs(10));
            eprintln!("Test Qt : délai maximal dépassé, aucune validation graphique.");
            std::process::exit(1);
        });
    }
    let mut application = QGuiApplication::new();
    let mut engine = QQmlApplicationEngine::new();
    let Some(mut engine_pin) = engine.as_mut() else {
        eprintln!("Impossible de créer le moteur graphique Qt.");
        return ExitCode::FAILURE;
    };
    engine_pin
        .as_mut()
        .on_object_creation_failed(|_, _| {
            eprintln!("Impossible de charger l’interface Qt.");
            std::process::exit(1);
        })
        .release();
    {
        let base: std::pin::Pin<&mut QQmlEngine> = engine_pin.as_mut().upcast_pin();
        base.on_exit(|_, code| std::process::exit(code)).release();
    }
    engine_pin.load(&QUrl::from("qrc:/qt/qml/Gestalt/Fido2/qml/Main.qml"));
    let Some(app) = application.as_mut() else {
        eprintln!("Impossible de créer l’application Qt.");
        return ExitCode::FAILURE;
    };
    let code = app.exec();
    // Les objets QML et leur stockage local doivent être détruits avant Qt.
    // process::exit sauterait les destructeurs des deux UniquePtr.
    drop(engine);
    drop(application);
    ExitCode::from(u8::try_from(code).unwrap_or(1))
}
