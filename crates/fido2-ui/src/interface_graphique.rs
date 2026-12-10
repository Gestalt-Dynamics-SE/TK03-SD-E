//! État de présentation indépendant de Qt ; aucune règle de sécurité.
use fido2_client_ada::{
    moteur_ada,
    rapport_diagnostic::{self, Action, Rapport},
};
use std::sync::mpsc::{self, Receiver};

#[derive(Default)]
pub struct Interface {
    pub demonstration: bool,
    pub rapport: Option<Rapport>,
    pub erreur: Option<String>,
    attente: Option<Receiver<Result<Rapport, String>>>,
}
impl Interface {
    pub fn occupe(&self) -> bool {
        self.attente.is_some()
    }
    pub fn changer_mode(&mut self, demonstration: bool) {
        if self.occupe() {
            return;
        }
        self.demonstration = demonstration;
        self.rapport = None;
        self.erreur = None;
    }
    pub fn lancer(&mut self, action: Action) {
        if self.occupe() {
            return;
        }
        self.rapport = None;
        self.erreur = None;
        if self.demonstration {
            self.rapport = Some(rapport_diagnostic::demonstration(action));
        } else {
            let (tx, rx) = mpsc::channel();
            self.attente = Some(rx);
            std::thread::spawn(move || {
                let _ = tx.send(moteur_ada::appeler(action));
            });
        }
    }
    pub fn recevoir(&mut self) {
        let Some(rx) = &self.attente else {
            return;
        };
        match rx.try_recv() {
            Ok(result) => {
                self.attente = None;
                match result {
                    Ok(report) => self.rapport = Some(report),
                    Err(error) => self.erreur = Some(error),
                }
            }
            Err(mpsc::TryRecvError::Disconnected) => {
                self.attente = None;
                self.erreur = Some("Le diagnostic a été interrompu. Aucun résultat validé.".into());
            }
            Err(mpsc::TryRecvError::Empty) => (),
        }
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn demonstration_sans_moteur_et_effacement_au_changement() {
        let mut state = Interface::default();
        assert!(!state.demonstration);
        assert!(state.rapport.is_none());
        assert!(!state.occupe());
        state.changer_mode(true);
        for action in [Action::Prerequis, Action::Cles] {
            state.lancer(action);
            assert!(!state.occupe());
            assert!(state.rapport.as_ref().unwrap().titre.contains("fictif"));
        }
        state.changer_mode(false);
        assert!(state.rapport.is_none());
        assert!(!state.occupe());
    }

    #[test]
    fn attente_interdit_double_action_et_changement_de_mode() {
        let (tx, rx) = mpsc::channel();
        let mut state = Interface {
            attente: Some(rx),
            demonstration: true,
            ..Interface::default()
        };
        state.changer_mode(false);
        state.lancer(Action::Cles);
        assert!(state.demonstration && state.occupe());
        assert!(state.rapport.is_none());
        state.recevoir();
        assert!(state.occupe());
        tx.send(Err("Erreur simulée".into())).unwrap();
        state.recevoir();
        assert!(!state.occupe());
        assert_eq!(state.erreur.as_deref(), Some("Erreur simulée"));
    }

    #[test]
    fn canal_interrompu_ne_devient_pas_un_succes() {
        let (tx, rx) = mpsc::channel();
        let mut state = Interface {
            attente: Some(rx),
            ..Interface::default()
        };
        drop(tx);
        state.recevoir();
        assert!(!state.occupe());
        assert!(state.erreur.is_some());
        assert!(state.rapport.is_none());
    }

    #[test]
    fn reponse_asynchrone_fictive_est_presentee() {
        let (tx, rx) = mpsc::channel();
        let mut state = Interface {
            attente: Some(rx),
            ..Interface::default()
        };
        tx.send(Ok(rapport_diagnostic::demonstration(Action::Cles)))
            .unwrap();
        state.recevoir();
        assert!(!state.occupe());
        assert!(state.erreur.is_none());
        assert_eq!(state.rapport.unwrap().lignes[0].0, "Clé de démonstration");
    }
}
