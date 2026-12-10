use crate::interface_graphique::Interface;
use crate::pont_qt::ffi;
use cxx_qt::CxxQtType;
use cxx_qt_lib::QString;
use fido2_client_ada::rapport_diagnostic::Action;
use fido2_client_ada::session_auth::{Event, Operation, Profile, Session};
use std::pin::Pin;
use std::sync::mpsc::TryRecvError;

pub struct ControleurRust {
    pub(crate) demonstration: bool,
    pub(crate) occupe: bool,
    pub(crate) titre: QString,
    pub(crate) resultat: QString,
    pub(crate) details: QString,
    pub(crate) erreur: QString,
    pub(crate) smoke: bool,
    pub(crate) auth_active: bool,
    pub(crate) auth_busy: bool,
    pub(crate) auth_text: QString,
    pub(crate) auth_prompt: QString,
    pub(crate) auth_secret: bool,
    pub(crate) auth_plan: QString,
    pub(crate) auth_plan_text: QString,
    pub(crate) auth_state: QString,
    session: Option<Session>,
    session_ready: bool,
    session_closing: bool,
    annulation_demandee: bool,
    etat: Interface,
}
impl Default for ControleurRust {
    fn default() -> Self {
        let smoke = std::env::args().any(|arg| arg == "--smoke-test");
        Self {
            demonstration: smoke,
            occupe: false,
            titre: QString::from("Aucun diagnostic lancé."),
            resultat: QString::default(),
            details: QString::default(),
            erreur: QString::default(),
            smoke,
            auth_active: false,
            auth_busy: false,
            auth_text: QString::from("Session administrateur fermée."),
            auth_prompt: QString::default(),
            auth_secret: true,
            auth_plan: QString::default(),
            auth_plan_text: QString::default(),
            auth_state: QString::from(
                "Preuves isolées : clé et mot de passe non testés. État sudo non vérifié.",
            ),
            session: None,
            session_ready: false,
            session_closing: false,
            annulation_demandee: false,
            etat: {
                let mut etat = Interface::default();
                etat.changer_mode(smoke);
                etat
            },
        }
    }
}
impl ffi::Controleur {
    pub fn diagnostic_test(self: Pin<&mut Self>, message: QString) {
        if *self.smoke() {
            eprintln!("Test Qt : {message}");
        }
    }
    fn synchroniser(mut self: Pin<&mut Self>) {
        let state = &self.rust().etat;
        let busy = state.occupe() || self.rust().auth_busy;
        let demo = state.demonstration;
        let (title, rows, details) = match &state.rapport {
            Some(r) => (
                r.titre.clone(),
                r.lignes
                    .iter()
                    .map(|(k, v)| format!("{k}\n{v}"))
                    .collect::<Vec<_>>()
                    .join("\n\n"),
                r.detail.clone(),
            ),
            None => (
                "Aucun diagnostic lancé.".into(),
                String::new(),
                String::new(),
            ),
        };
        let error = state.erreur.clone().unwrap_or_default();
        self.as_mut().set_demonstration(demo);
        self.as_mut().set_occupe(busy);
        self.as_mut().set_titre(QString::from(title.as_str()));
        self.as_mut().set_resultat(QString::from(rows.as_str()));
        self.as_mut().set_details(QString::from(details.as_str()));
        self.as_mut().set_erreur(QString::from(error.as_str()));
    }
    pub fn changer_mode(mut self: Pin<&mut Self>, demonstration: bool) {
        // Smoke mode cannot initiate a real diagnostic.
        if *self.smoke() || *self.auth_active() {
            return;
        }
        self.as_mut().rust_mut().etat.changer_mode(demonstration);
        self.synchroniser();
    }
    pub fn lancer(mut self: Pin<&mut Self>, cles: bool) {
        if *self.auth_active() {
            return;
        }
        self.as_mut().rust_mut().etat.lancer(if cles {
            Action::Cles
        } else {
            Action::Prerequis
        });
        self.synchroniser();
    }
    pub fn recevoir(mut self: Pin<&mut Self>) {
        self.as_mut().rust_mut().etat.recevoir();
        self.as_mut().recevoir_auth();
        self.synchroniser();
    }

    pub fn auth_ouvrir(mut self: Pin<&mut Self>) {
        if *self.smoke() || *self.demonstration() || *self.occupe() || *self.auth_active() {
            return;
        }
        self.as_mut().rust_mut().session = Some(Session::open());
        self.as_mut().rust_mut().session_ready = false;
        self.as_mut().rust_mut().session_closing = false;
        self.as_mut().rust_mut().annulation_demandee = false;
        self.as_mut().set_auth_active(true);
        self.as_mut().set_auth_busy(true);
        self.as_mut().set_auth_plan(QString::default());
        self.as_mut().set_auth_plan_text(QString::default());
        self.as_mut()
            .set_auth_text(QString::from("Ouverture de la session administrateur…"));
        self.as_mut().set_auth_state(QString::from(
            "État à vérifier auprès du moteur ; aucune preuve déduite.",
        ));
        self.synchroniser();
    }
    pub fn auth_fermer(mut self: Pin<&mut Self>) {
        let mut state = self.as_mut().rust_mut();
        let Some(session) = &mut state.session else {
            return;
        };
        session.close();
        self.as_mut().rust_mut().session_ready = false;
        self.as_mut().rust_mut().session_closing = true;
        self.as_mut().set_auth_busy(true);
        self.as_mut().set_auth_prompt(QString::default());
        self.as_mut().set_auth_plan(QString::default());
        self.as_mut().set_auth_state(QString::from(
            "Fermeture en cours. État système à vérifier ; aucune restauration présumée.",
        ));
        self.as_mut().set_auth_text(QString::from(
            "Fermeture demandée au helper par fin du canal d’entrée.",
        ));
        self.synchroniser();
    }
    fn envoyer_auth(mut self: Pin<&mut Self>, operation: Operation) {
        if *self.demonstration() || *self.smoke() || *self.auth_busy() {
            return;
        }
        let Some(session) = &self.rust().session else {
            return;
        };
        let result = session.operation(operation);
        self.as_mut().set_auth_plan(QString::default());
        match result {
            Ok(()) => {
                self.as_mut().rust_mut().annulation_demandee = false;
                self.as_mut().set_auth_busy(true);
                self.as_mut()
                    .set_auth_text(QString::from("Opération en cours…"));
            }
            Err(error) => self.as_mut().set_auth_text(QString::from(error.as_str())),
        }
        self.synchroniser();
    }
    pub fn auth_action(self: Pin<&mut Self>, action: i32, pin: bool) {
        let profile = if pin { Profile::Pin } else { Profile::Touch };
        let operation = match action {
            1 => Operation::Enroll(profile),
            2 => Operation::TestKey(profile),
            3 => Operation::TestPassword,
            4 => Operation::Plan(profile),
            6 => Operation::Rollback,
            7 => Operation::Status,
            _ => return,
        };
        self.envoyer_auth(operation);
    }
    pub fn auth_appliquer(self: Pin<&mut Self>, plan: QString) {
        if plan != *self.auth_plan() || plan.is_empty() {
            return;
        }
        self.envoyer_auth(Operation::Apply(plan.to_string()));
    }
    pub fn auth_repondre(mut self: Pin<&mut Self>, reponse: QString) {
        if self.rust().annulation_demandee || self.auth_prompt().is_empty() {
            return;
        }
        let Some(session) = &self.rust().session else {
            return;
        };
        match session.response(reponse.to_string()) {
            Ok(()) => self.as_mut().set_auth_prompt(QString::default()),
            Err(error) => self.as_mut().set_auth_text(QString::from(error.as_str())),
        }
    }
    pub fn auth_annuler(mut self: Pin<&mut Self>) {
        if !self.rust().session_ready {
            self.auth_fermer();
            return;
        }
        if !*self.auth_busy() || self.rust().annulation_demandee {
            return;
        }
        let Some(session) = &self.rust().session else {
            return;
        };
        let result = session.cancel();
        if let Err(error) = result {
            self.as_mut().set_auth_text(QString::from(error.as_str()));
        } else {
            self.as_mut().rust_mut().annulation_demandee = true;
            self.as_mut().set_auth_prompt(QString::default());
            self.as_mut().set_auth_plan(QString::default());
            self.as_mut().set_auth_text(QString::from(
                "Annulation demandée ; attente du résultat du moteur.",
            ));
        }
    }
    fn recevoir_auth(mut self: Pin<&mut Self>) {
        for _ in 0..32 {
            let Some(session) = &self.rust().session else {
                break;
            };
            let event = match session.poll() {
                Ok(event) => event,
                Err(TryRecvError::Empty) => break,
                Err(TryRecvError::Disconnected) => {
                    Event::Closed("Canal du helper interrompu ; état à vérifier.".into())
                }
            };
            if self.rust().session_closing && !matches!(event, Event::Closed(_)) {
                continue;
            }
            match event {
                Event::Ready(text) => {
                    self.as_mut().rust_mut().session_ready = true;
                    self.as_mut().set_auth_busy(false);
                    self.as_mut().set_auth_text(QString::from(text.as_str()));
                }
                Event::Info(text) => self.as_mut().set_auth_text(QString::from(text.as_str())),
                Event::Prompt { text, secret } => {
                    if self.rust().annulation_demandee {
                        continue;
                    }
                    self.as_mut().set_auth_secret(secret);
                    self.as_mut().set_auth_prompt(QString::from(text.as_str()));
                }
                Event::Plan { text, plan } => {
                    if self.rust().annulation_demandee {
                        continue;
                    }
                    self.as_mut()
                        .set_auth_plan_text(QString::from(text.as_str()));
                    self.as_mut().set_auth_text(QString::from(text.as_str()));
                    self.as_mut().set_auth_plan(QString::from(plan.as_str()));
                }
                Event::Result { text, status } => {
                    self.as_mut().rust_mut().annulation_demandee = false;
                    self.as_mut().set_auth_busy(false);
                    self.as_mut().set_auth_prompt(QString::default());
                    if status != "ok" {
                        self.as_mut().set_auth_plan(QString::default());
                        self.as_mut().set_auth_state(QString::from("Résultat incomplet ou en erreur : preuves à revérifier. Aucun retour arrière présumé."));
                    }
                    self.as_mut().set_auth_text(QString::from(
                        format!("Résultat {status} : {text}").as_str(),
                    ));
                }
                Event::State {
                    text,
                    key_tested,
                    password_tested,
                    applied,
                } => {
                    let state = format!(
                        "PREUVES ISOLÉES — clé : {} ; mot de passe : {}.\nÉtat sudo rapporté par le moteur : {}.\n{text}\nCes tests ne valident pas globalement l’authentification de la machine.",
                        if key_tested {
                            "test isolé réussi"
                        } else {
                            "non testée"
                        },
                        if password_tested {
                            "test isolé réussi"
                        } else {
                            "non testé"
                        },
                        if applied {
                            "configuration appliquée"
                        } else {
                            "aucune application attestée par cette réponse ; restauration non déduite"
                        }
                    );
                    self.as_mut().set_auth_state(QString::from(state.as_str()));
                }
                Event::Closed(text) => {
                    self.as_mut().rust_mut().session = None;
                    self.as_mut().rust_mut().session_ready = false;
                    self.as_mut().rust_mut().session_closing = false;
                    self.as_mut().set_auth_active(false);
                    self.as_mut().set_auth_busy(false);
                    self.as_mut().set_auth_prompt(QString::default());
                    self.as_mut().set_auth_plan(QString::default());
                    self.as_mut().set_auth_state(QString::from("Canal de session fermé. État système à vérifier ; aucune restauration présumée."));
                    self.as_mut().set_auth_text(QString::from(text.as_str()));
                    break;
                }
            }
        }
    }
}
