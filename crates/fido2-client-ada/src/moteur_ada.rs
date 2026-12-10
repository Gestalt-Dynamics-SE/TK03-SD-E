//! Liaison locale avec le moteur autonome. Aucune règle PAM dans cette couche.
use crate::rapport_diagnostic::{self, Action, Rapport};
use std::{
    io::Read,
    path::PathBuf,
    process::{Command, Stdio},
    sync::mpsc,
    thread,
    time::{Duration, Instant},
};

const LIMITE: u64 = 65_536;

fn executable() -> Result<PathBuf, String> {
    let gui = std::env::current_exe().map_err(|_| "Emplacement de l’interface inconnu.")?;
    // Les deux exécutables sont livrés ensemble. Aucun chemin fourni par PATH.
    Ok(gui
        .parent()
        .ok_or("Dossier de l’interface inconnu.")?
        .join(format!("gd_fido2{}", std::env::consts::EXE_SUFFIX)))
}

fn lire_flux(stream: impl Read) -> std::io::Result<Vec<u8>> {
    let mut data = Vec::new();
    stream.take(LIMITE + 1).read_to_end(&mut data)?;
    Ok(data)
}

pub fn appeler(action: Action) -> Result<Rapport, String> {
    let mut child = Command::new(executable()?)
        .args([action.commande(), "--json"])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|_| {
            "Moteur Ada indisponible. Vérifiez que gd_fido2 accompagne l’interface.".to_owned()
        })?;
    let (Some(stdout), Some(stderr)) = (child.stdout.take(), child.stderr.take()) else {
        let _ = child.kill();
        let _ = child.wait();
        return Err("Les canaux du moteur ne sont pas disponibles.".into());
    };
    let (out_tx, out_rx) = mpsc::sync_channel(1);
    let (err_tx, err_rx) = mpsc::sync_channel(1);
    thread::spawn(move || {
        let _ = out_tx.send(lire_flux(stdout));
    });
    thread::spawn(move || {
        let _ = err_tx.send(lire_flux(stderr));
    });
    let start = Instant::now();
    let result = loop {
        match child.try_wait() {
            Ok(Some(status)) => break Ok(status),
            Ok(None) if start.elapsed() < Duration::from_secs(6) => {
                thread::sleep(Duration::from_millis(20))
            }
            _ => {
                let _ = child.kill();
                let _ = child.wait();
                break Err("Le moteur ne répond pas. Opération interrompue.".to_owned());
            }
        }
    };
    let status = result?;
    let deadline = Duration::from_secs(6);
    let output = out_rx
        .recv_timeout(deadline.saturating_sub(start.elapsed()))
        .map_err(|_| "Lecture interrompue.")?
        .map_err(|_| "Réponse du moteur inaccessible.")?;
    let errors = err_rx
        .recv_timeout(deadline.saturating_sub(start.elapsed()))
        .map_err(|_| "Lecture interrompue.")?
        .map_err(|_| "Diagnostic du moteur inaccessible.")?;
    if output.len() > LIMITE as usize || errors.len() > LIMITE as usize {
        return Err("Réponse trop volumineuse. Aucun résultat validé.".into());
    }
    if !errors.is_empty() {
        return Err("Le moteur a signalé une erreur d’exécution.".into());
    }
    rapport_diagnostic::lire(action, &output, status.code().unwrap_or(-1))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lecture_bornee_detecte_le_depassement() {
        let input = vec![b'x'; LIMITE as usize + 100];
        let result = lire_flux(input.as_slice()).expect("lecture en mémoire");
        assert_eq!(result.len(), LIMITE as usize + 1);
    }

    #[test]
    fn lecture_conserve_les_erreurs() {
        struct Erreur;
        impl Read for Erreur {
            fn read(&mut self, _: &mut [u8]) -> std::io::Result<usize> {
                Err(std::io::Error::other("erreur simulée"))
            }
        }
        assert!(lire_flux(Erreur).is_err());
    }
}
