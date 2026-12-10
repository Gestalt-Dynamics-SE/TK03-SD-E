//! Traduit les réponses du moteur en données affichables, sans décider de la sécurité.
use serde_json::Value;

#[derive(Clone, Copy, PartialEq)]
pub enum Action {
    Prerequis,
    Cles,
}
impl Action {
    pub fn commande(self) -> &'static str {
        match self {
            Self::Prerequis => "diagnose",
            Self::Cles => "devices",
        }
    }
}

pub struct Rapport {
    pub titre: String,
    pub lignes: Vec<(String, String)>,
    pub detail: String,
}

pub fn lire(action: Action, bytes: &[u8], code: i32) -> Result<Rapport, String> {
    let value: Value = serde_json::from_slice(bytes)
        .map_err(|_| "Réponse illisible du moteur. Aucun résultat validé.".to_owned())?;
    if value["protocol_version"] != 1
        || value["module"] != "fido2"
        || value["command"] != action.commande()
        || value["mode"] != "read_only"
        || value["changes_applied"] != false
        || value["authentication"] != "not_tested"
        || value["password_fallback"] != "not_verified"
        || !((code == 3 && value["status"] == "partial")
            || (code == 1 && value["status"] == "error"))
    {
        return Err("Réponse incompatible ou incohérente du moteur. Aucun résultat validé.".into());
    }
    let mut lignes = Vec::new();
    let titre;
    match action {
        Action::Prerequis => {
            if code != 3 {
                return Err("Le diagnostic a échoué.".into());
            }
            for (key, label) in [
                ("os_release", "Identification Linux"),
                ("pam_directory", "Configuration d’authentification"),
                ("fido2_token", "Outil de découverte des clés"),
                ("pamu2fcfg", "Outil d’enregistrement des clés"),
                ("pamtester", "Outil externe facultatif (pamtester)"),
            ] {
                let state = match value["checks"][key].as_str() {
                    Some("present") => "Présent — fonctionnement non vérifié",
                    Some("absent") => "Non trouvé dans cet environnement",
                    Some("unknown") => "Impossible à vérifier",
                    _ => return Err("État de diagnostic inconnu.".into()),
                };
                lignes.push((label.into(), state.into()));
            }
            lignes.push((
                "Tests natifs du moteur".into(),
                "L’absence de pamtester n’empêche pas les tests natifs utilisant libpam.".into(),
            ));
            titre = "Prérequis examinés — validation partielle";
        }
        Action::Cles => {
            let (label, attendu) = match value["inventory"].as_str() {
                Some("devices_reported") => ("Périphériques signalés — capacités non vérifiées", 3),
                Some("none_visible") => ("Aucune clé visible dans cet environnement", 3),
                Some("tool_missing") => ("Outil FIDO2 introuvable", 1),
                Some("tool_error") => ("Découverte impossible — vérifier les droits et l’outil", 1),
                Some("timeout") => ("Délai dépassé — découverte interrompue", 1),
                Some("output_limit") => ("Réponse trop volumineuse — découverte interrompue", 1),
                _ => return Err("État d’inventaire inconnu.".into()),
            };
            if code != attendu {
                return Err("Résultat d’inventaire incohérent.".into());
            }
            titre = label;
            lignes.push(("Clés FIDO2 / U2F".into(), label.into()));
        }
    }
    // Show serialized JSON, never interpreted terminal control characters.
    Ok(Rapport {
        titre: titre.into(),
        lignes,
        detail: serde_json::to_string_pretty(&value)
            .map_err(|_| "Impossible de préparer les détails du diagnostic.".to_owned())?,
    })
}

pub fn demonstration(action: Action) -> Rapport {
    Rapport {
        titre: "Exemple fictif — aucune lecture du système".into(),
        lignes: match action {
            Action::Prerequis => vec![
                (
                    "Outil de découverte des clés".into(),
                    "Exemple : présent".into(),
                ),
                (
                    "Outil de test d’authentification".into(),
                    "Exemple : non installé".into(),
                ),
            ],
            Action::Cles => vec![(
                "Clé de démonstration".into(),
                "Exemple uniquement — capacités non vérifiées".into(),
            )],
        },
        detail: "Données fictives intégrées à l’interface. Aucun appel du moteur Ada.".into(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn inventaire(etat: &str, statut: &str) -> Value {
        serde_json::json!({
            "protocol_version": 1, "module": "fido2", "command": "devices",
            "mode": "read_only", "status": statut, "inventory": etat,
            "changes_applied": false, "authentication": "not_tested",
            "password_fallback": "not_verified"
        })
    }

    #[test]
    fn refuse_chaque_rupture_du_contrat() {
        for (champ, valeur) in [
            ("protocol_version", serde_json::json!(2)),
            ("module", serde_json::json!("autre")),
            ("command", serde_json::json!("diagnose")),
            ("mode", serde_json::json!("write")),
            ("changes_applied", serde_json::json!(true)),
            ("authentication", serde_json::json!("success")),
            ("password_fallback", serde_json::json!("verified")),
            ("status", serde_json::json!("ok")),
            ("inventory", serde_json::json!("unknown_state")),
        ] {
            let mut document = inventaire("none_visible", "partial");
            document[champ] = valeur;
            let bytes = serde_json::to_vec(&document).unwrap();
            assert!(lire(Action::Cles, &bytes, 3).is_err(), "{champ}");
            document.as_object_mut().unwrap().remove(champ);
            let bytes = serde_json::to_vec(&document).unwrap();
            assert!(lire(Action::Cles, &bytes, 3).is_err(), "missing {champ}");
        }
    }

    #[test]
    fn distingue_tous_les_etats_et_leurs_codes() {
        for (etat, statut, code) in [
            ("devices_reported", "partial", 3),
            ("none_visible", "partial", 3),
            ("tool_missing", "error", 1),
            ("tool_error", "error", 1),
            ("timeout", "error", 1),
            ("output_limit", "error", 1),
        ] {
            let bytes = serde_json::to_vec(&inventaire(etat, statut)).unwrap();
            assert!(lire(Action::Cles, &bytes, code).is_ok(), "{etat}");
            for mauvais_code in [0, 2, -1, if code == 1 { 3 } else { 1 }] {
                assert!(lire(Action::Cles, &bytes, mauvais_code).is_err(), "{etat}");
            }
        }
    }

    #[test]
    fn conserve_les_controles_comme_texte_echappe() {
        let mut document = inventaire("devices_reported", "partial");
        document["listing_escaped_bytes"] = serde_json::json!("<b>clé</b>\u{1b}[31m");
        let bytes = serde_json::to_vec(&document).unwrap();
        let rapport = lire(Action::Cles, &bytes, 3).unwrap();
        assert!(!rapport.detail.contains('\u{1b}'));
        assert!(rapport.detail.contains("\\u001b"));
    }
    #[test]
    fn rejette_les_faux_succes_et_reponses_incompatibles() {
        for data in [b"{}".as_slice(), b"not json", b"{\"status\":\"ok\"}"] {
            assert!(lire(Action::Prerequis, data, 0).is_err());
        }
    }
    #[test]
    fn accepte_absence_visible_sans_promesse_de_securite() {
        let data = br#"{"protocol_version":1,"module":"fido2","command":"devices","mode":"read_only","status":"partial","inventory":"none_visible","changes_applied":false,"authentication":"not_tested","password_fallback":"not_verified"}"#;
        assert!(lire(Action::Cles, data, 3).is_ok());
        assert!(lire(Action::Cles, data, 0).is_err());
        assert!(lire(Action::Prerequis, data, 3).is_err());
    }
}
