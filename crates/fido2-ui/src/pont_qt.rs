//! Frontière native Qt : seuls les types Qt sont déclarés via CXX-Qt.
//! Les références et durées de vie sont gérées par CXX-Qt ; aucun pointeur brut
//! ni décision de sécurité dans ce module. Le reste du code interdit unsafe.
use crate::controleur_qt::ControleurRust;
#[cxx_qt::bridge]
pub mod ffi {
    unsafe extern "C++" {
        // QChar doit être complet avant les templates Qt (GCC 16).
        include!("QtCore/QChar");
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
    }
    extern "RustQt" {
        #[qobject]
        #[qml_element]
        #[qproperty(bool, demonstration)]
        #[qproperty(bool, occupe)]
        #[qproperty(QString, titre)]
        #[qproperty(QString, resultat)]
        #[qproperty(QString, details)]
        #[qproperty(QString, erreur)]
        #[qproperty(bool, smoke)]
        #[qproperty(bool, auth_active)]
        #[qproperty(bool, auth_busy)]
        #[qproperty(QString, auth_text)]
        #[qproperty(QString, auth_prompt)]
        #[qproperty(bool, auth_secret)]
        #[qproperty(QString, auth_plan)]
        #[qproperty(QString, auth_plan_text)]
        #[qproperty(QString, auth_state)]
        type Controleur = super::ControleurRust;
        #[qinvokable]
        fn changer_mode(self: Pin<&mut Controleur>, demonstration: bool);
        #[qinvokable]
        fn lancer(self: Pin<&mut Controleur>, cles: bool);
        #[qinvokable]
        fn recevoir(self: Pin<&mut Controleur>);
        #[qinvokable]
        fn diagnostic_test(self: Pin<&mut Controleur>, message: QString);
        #[qinvokable]
        fn auth_ouvrir(self: Pin<&mut Controleur>);
        #[qinvokable]
        fn auth_fermer(self: Pin<&mut Controleur>);
        #[qinvokable]
        fn auth_action(self: Pin<&mut Controleur>, action: i32, pin: bool);
        #[qinvokable]
        fn auth_appliquer(self: Pin<&mut Controleur>, plan: QString);
        #[qinvokable]
        fn auth_repondre(self: Pin<&mut Controleur>, reponse: QString);
        #[qinvokable]
        fn auth_annuler(self: Pin<&mut Controleur>);
    }
}
