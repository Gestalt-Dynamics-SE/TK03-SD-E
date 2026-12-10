//! Assemble une candidate locale ; n'installe rien et ne lance aucun diagnostic.
#![forbid(unsafe_code)]
#![deny(warnings)]

use std::{env, error::Error, fs, os::unix::fs::PermissionsExt, path::Path, process::Command};

type Resultat<T> = Result<T, Box<dyn Error>>;

fn sortie(programme: &str, arguments: &[&str]) -> Resultat<String> {
    let resultat = Command::new(programme)
        .env("LC_ALL", "C")
        .args(arguments)
        .output()?;
    if !resultat.status.success() || !resultat.stderr.is_empty() {
        return Err(format!(
            "{programme} a échoué : {}",
            String::from_utf8_lossy(&resultat.stderr)
        )
        .into());
    }
    Ok(String::from_utf8(resultat.stdout)?)
}

fn inspecter(chemin: &str, qt: bool) -> Resultat<String> {
    let entete = sortie("readelf", &["-h", chemin])?;
    if !entete.contains("ELF64") || !entete.contains("X86-64") {
        return Err("Cette recette candidate ne prend en charge que ELF Linux x86-64.".into());
    }
    let dynamique = sortie("readelf", &["-d", chemin])?;
    if qt && !dynamique.contains("libQt6") {
        return Err(
            "La GUI fournie n'est pas liée à Qt 6 ; refus d'emballer l'ancienne GUI.".into(),
        );
    }
    let versions = sortie("readelf", &["--version-info", chemin])?;
    Ok(format!("{entete}\n{dynamique}\n{versions}"))
}

fn executer() -> Resultat<()> {
    let args: Vec<String> = env::args().collect();
    if args.len() != 5 {
        return Err(
            "Usage : assembler GUI_ELF MOTEUR_ADA_ELF HELPER_AUTH_ELF NOUVEAU_DOSSIER_SORTIE"
                .into(),
        );
    }
    if Path::new(&args[3]).file_name().and_then(|nom| nom.to_str()) != Some("gd_fido2_auth") {
        return Err("Le helper fourni doit porter le nom gd_fido2_auth.".into());
    }
    if Path::new(&args[2]).file_name().and_then(|nom| nom.to_str()) != Some("gd_fido2") {
        return Err(
            "Le moteur fourni doit porter le nom gd_fido2 ; un exécutable de test est refusé."
                .into(),
        );
    }
    inspecter(&args[1], true)?;
    inspecter(&args[2], false)?;
    inspecter(&args[3], false)?;
    // Aucun écrasement ou nettoyage d'un résultat antérieur.
    let destination = Path::new(&args[4]);
    fs::create_dir(destination)?;
    let destination = fs::canonicalize(destination)?;
    let racine = destination.join("sorry-dave-esc-candidate");
    let bin = racine.join("usr/libexec/gestalt-fido2");
    let bureau = racine.join("usr/share/applications");
    let doc = racine.join("usr/share/doc/sorry-dave-esc");
    fs::create_dir_all(&bin)?;
    fs::create_dir_all(&bureau)?;
    fs::create_dir_all(&doc)?;
    fs::copy(&args[1], bin.join("gestalt-fido2"))?;
    fs::copy(&args[2], bin.join("gd_fido2"))?;
    fs::copy(&args[3], bin.join("gd_fido2_auth"))?;
    for nom in ["gestalt-fido2", "gd_fido2", "gd_fido2_auth"] {
        fs::set_permissions(bin.join(nom), fs::Permissions::from_mode(0o755))?;
    }
    let policy =
        racine.join("usr/share/polkit-1/actions/org.gestalt-dynamics.sorry-dave-esc.policy");
    fs::create_dir_all(policy.parent().ok_or("Dossier de politique absent")?)?;
    // Modes du contenu livré, indépendants du masque de permissions du builder.
    for dossier in [
        "",
        "usr",
        "usr/libexec",
        "usr/libexec/gestalt-fido2",
        "usr/share",
        "usr/share/applications",
        "usr/share/doc",
        "usr/share/doc/sorry-dave-esc",
        "usr/share/polkit-1",
        "usr/share/polkit-1/actions",
    ] {
        fs::set_permissions(racine.join(dossier), fs::Permissions::from_mode(0o755))?;
    }
    fs::write(
        &policy,
        include_str!("../distribution/org.gestalt-dynamics.sorry-dave-esc.policy"),
    )?;
    fs::set_permissions(policy, fs::Permissions::from_mode(0o644))?;
    fs::write(
        bureau.join("sorry-dave-esc.desktop"),
        include_str!("../distribution/sorry-dave-esc.desktop"),
    )?;
    fs::write(
        doc.join("LIMITES.md"),
        include_str!("../distribution/LIMITES.md"),
    )?;
    for fichier in [
        bureau.join("sorry-dave-esc.desktop"),
        doc.join("LIMITES.md"),
    ] {
        fs::set_permissions(fichier, fs::Permissions::from_mode(0o644))?;
    }
    let gui_copie = bin.join("gestalt-fido2");
    let ada_copie = bin.join("gd_fido2");
    let auth_copie = bin.join("gd_fido2_auth");
    // Les preuves portent sur les fichiers copiés et réellement archivés.
    let gui = inspecter(gui_copie.to_str().ok_or("Chemin non UTF-8")?, true)?;
    let moteur = inspecter(ada_copie.to_str().ok_or("Chemin non UTF-8")?, false)?;
    fs::write(destination.join("dependances-gui.txt"), gui)?;
    fs::write(destination.join("dependances-moteur.txt"), moteur)?;
    fs::write(
        destination.join("dependances-authentification.txt"),
        inspecter(auth_copie.to_str().ok_or("Chemin non UTF-8")?, false)?,
    )?;
    let empreintes = sortie(
        "sha256sum",
        &[
            gui_copie.to_str().ok_or("Chemin non UTF-8")?,
            ada_copie.to_str().ok_or("Chemin non UTF-8")?,
            auth_copie.to_str().ok_or("Chemin non UTF-8")?,
        ],
    )?;
    fs::write(destination.join("SHA256SUMS-binaires.txt"), empreintes)?;
    let archive = destination.join("sorry-dave-esc-candidate-linux-x86_64.tar.gz");
    sortie(
        "tar",
        &[
            "--owner=0",
            "--group=0",
            "--numeric-owner",
            "-czf",
            archive.to_str().ok_or("Chemin non UTF-8")?,
            "-C",
            destination.to_str().ok_or("Chemin non UTF-8")?,
            "sorry-dave-esc-candidate",
        ],
    )?;
    let empreinte_archive = sortie("sha256sum", &[archive.to_str().ok_or("Chemin non UTF-8")?])?;
    fs::write(
        destination.join("SHA256SUMS-archive.txt"),
        empreinte_archive,
    )?;
    println!("Candidate assemblée : {}", archive.display());
    println!("Aucune installation. Les bibliothèques système ne sont pas embarquées.");
    Ok(())
}

fn main() {
    if let Err(erreur) = executer() {
        eprintln!("Assemblage refusé ou incomplet : {erreur}");
        std::process::exit(1);
    }
}
