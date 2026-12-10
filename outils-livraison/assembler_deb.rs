//! Assemblage Debian natif avec calcul réel des dépendances ELF.
#![forbid(unsafe_code)]
#![deny(warnings)]
use std::{env, error::Error, fs, os::unix::fs::PermissionsExt, path::Path, process::Command};
type Resultat<T> = Result<T, Box<dyn Error>>;
fn commande(programme: &str, args: &[&str], dossier: &Path) -> Resultat<String> {
    let out = Command::new(programme)
        .args(args)
        .current_dir(dossier)
        .env("LC_ALL", "C")
        .output()?;
    if !out.status.success() || !out.stderr.is_empty() {
        return Err(format!(
            "{programme} : statut {} ; {}",
            out.status,
            String::from_utf8_lossy(&out.stderr)
        )
        .into());
    }
    Ok(String::from_utf8(out.stdout)?)
}
fn executer() -> Resultat<()> {
    let args: Vec<_> = env::args().collect();
    if args.len() != 5 {
        return Err("Usage : assembler_deb GUI ADA HELPER_AUTH NOUVEAU_DOSSIER".into());
    }
    let gui = fs::canonicalize(&args[1])?;
    let ada = fs::canonicalize(&args[2])?;
    let auth = fs::canonicalize(&args[3])?;
    for executable in [&gui, &ada, &auth] {
        let chemin = executable.to_str().ok_or("Chemin non UTF-8")?;
        let entete = commande("readelf", &["-h", chemin], Path::new("."))?;
        if !entete.contains("ELF64") || !entete.contains("X86-64") {
            return Err("Cette recette exige trois ELF Linux x86-64.".into());
        }
        let dynamique = commande("readelf", &["-d", chemin], Path::new("."))?;
        for ligne in dynamique.lines().filter(|l| l.contains("(NEEDED)")) {
            let nom = ligne
                .split('[')
                .nth(1)
                .and_then(|s| s.strip_suffix(']'))
                .ok_or("DT_NEEDED illisible")?;
            if nom.contains('/') || nom.is_empty() {
                return Err("SONAME non pris en charge".into());
            }
        }
    }
    if gui.file_name().and_then(|s| s.to_str()) != Some("gestalt-fido2")
        || ada.file_name().and_then(|s| s.to_str()) != Some("gd_fido2")
        || auth.file_name().and_then(|s| s.to_str()) != Some("gd_fido2_auth")
    {
        return Err("Noms des exécutables de production requis ; leur provenance doit être vérifiée séparément.".into());
    }
    fs::create_dir(&args[4])?;
    let dest = fs::canonicalize(&args[4])?;
    let root = dest.join("debian/sorry-dave-esc");
    let bin = root.join("usr/libexec/gestalt-fido2");
    fs::create_dir_all(&bin)?;
    fs::create_dir_all(root.join("usr/share/applications"))?;
    fs::create_dir_all(root.join("usr/share/doc/sorry-dave-esc"))?;
    fs::copy(gui, bin.join("gestalt-fido2"))?;
    fs::copy(ada, bin.join("gd_fido2"))?;
    fs::copy(auth, bin.join("gd_fido2_auth"))?;
    for nom in ["gestalt-fido2", "gd_fido2", "gd_fido2_auth"] {
        fs::set_permissions(bin.join(nom), fs::Permissions::from_mode(0o755))?;
    }
    let policy = root.join("usr/share/polkit-1/actions/org.gestalt-dynamics.sorry-dave-esc.policy");
    fs::create_dir_all(policy.parent().ok_or("Dossier de politique absent")?)?;
    fs::write(
        &policy,
        include_str!("../distribution/org.gestalt-dynamics.sorry-dave-esc.policy"),
    )?;
    fs::set_permissions(policy, fs::Permissions::from_mode(0o644))?;
    fs::write(
        root.join("usr/share/applications/sorry-dave-esc.desktop"),
        include_str!("../distribution/sorry-dave-esc.desktop"),
    )?;
    fs::write(
        root.join("usr/share/doc/sorry-dave-esc/LIMITES.md"),
        include_str!("../distribution/LIMITES-DEBIAN.md"),
    )?;
    for fichier in [
        "usr/share/applications/sorry-dave-esc.desktop",
        "usr/share/doc/sorry-dave-esc/LIMITES.md",
    ] {
        fs::set_permissions(root.join(fichier), fs::Permissions::from_mode(0o644))?;
    }
    fs::write(
        dest.join("debian/control"),
        "Source: sorry-dave-esc\nSection: utils\nPriority: optional\nMaintainer: Gestalt Dynamics\n\nPackage: sorry-dave-esc\nArchitecture: any\nDescription: Sorry-Dave-esc, diagnostic FIDO2 autonome\n Candidate de verification, lecture locale sans action automatique.\n",
    )?;
    fs::create_dir(root.join("DEBIAN"))?;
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
        "DEBIAN",
    ] {
        fs::set_permissions(root.join(dossier), fs::Permissions::from_mode(0o755))?;
    }
    // Employer les chemins natifs connus de dpkg. Sous Debian 12, certaines
    // bibliothèques sont enregistrées sous /lib même avec merged-/usr ; une
    // vue imposée sous /usr/lib casserait la vérification de leur propriétaire.
    let deps = commande(
        "dpkg-shlibdeps",
        &[
            "-O",
            "-edebian/sorry-dave-esc/usr/libexec/gestalt-fido2/gestalt-fido2",
            "-edebian/sorry-dave-esc/usr/libexec/gestalt-fido2/gd_fido2",
            "-edebian/sorry-dave-esc/usr/libexec/gestalt-fido2/gd_fido2_auth",
        ],
        &dest,
    )?;
    fs::write(dest.join("dependances-elf.txt"), &deps)?;
    let deps = deps
        .trim()
        .strip_prefix("shlibs:Depends=")
        .ok_or("Dépendances ELF non reconnues")?;
    if deps.contains('\n') || deps.is_empty() {
        return Err("Liste de dépendances invalide".into());
    }
    // Les symboles publics Qt_6 ne suffisent pas à exprimer la version minimale
    // qualifiée. Renforcer le plancher sans diminuer les exigences ELF calculées.
    let mut dependances: Vec<String> = deps.split(", ").map(str::to_owned).collect();
    for paquet in ["libqt6core6", "libqt6gui6", "libqt6qml6"] {
        let prefixe = format!("{paquet} (>= ");
        let entree = dependances
            .iter_mut()
            .find(|d| d.starts_with(&prefixe) || d.as_str() == paquet)
            .ok_or("Dépendance Qt native attendue absente ou non reconnue")?;
        if entree.as_str() == paquet {
            *entree = format!("{paquet} (>= 6.4)");
            continue;
        }
        let version = entree
            .strip_prefix(&prefixe)
            .and_then(|v| v.strip_suffix(')'))
            .ok_or("Borne Qt non reconnue")?;
        let comparaison = Command::new("dpkg")
            .args(["--compare-versions", version, "ge", "6.4"])
            .output()?;
        if !comparaison.stderr.is_empty() {
            return Err("Avertissement lors de la comparaison des versions Qt".into());
        }
        match comparaison.status.code() {
            Some(0) => (),
            Some(1) => *entree = format!("{paquet} (>= 6.4)"),
            _ => return Err("Comparaison des versions Qt impossible".into()),
        }
    }
    let deps = dependances.join(", ");
    let control = format!(
        "Package: sorry-dave-esc\nVersion: 0.1.0~candidate007\nSection: utils\nPriority: optional\nArchitecture: amd64\nMaintainer: Gestalt Dynamics\nConflicts: gestalt-fido2\nReplaces: gestalt-fido2\nDepends: {deps}, libpam-u2f, pamu2fcfg, fido2-tools, pkexec, polkitd, qml6-module-qtqml (>= 6.4), qml6-module-qtqml-models (>= 6.4), qml6-module-qtquick (>= 6.4), qml6-module-qtquick-controls (>= 6.4), qml6-module-qtquick-layouts (>= 6.4), qml6-module-qtquick-window (>= 6.4), qml6-module-qtquick-templates (>= 6.4), qml6-module-qtqml-workerscript (>= 6.4), qt6-qpa-plugins (>= 6.4), qt6-wayland (>= 6.4)\nDescription: Sorry-Dave-esc, interface FIDO2 Ada Rust Qt\n Candidate locale avec helper Polkit. Installation sans activation PAM.\n"
    );
    fs::write(root.join("DEBIAN/control"), control)?;
    fs::set_permissions(
        root.join("DEBIAN/control"),
        fs::Permissions::from_mode(0o644),
    )?;
    // Inventaire standard de contenu pour dpkg --verify ; la signature et les
    // empreintes de livraison SHA-256 restent des contrôles distincts.
    let md5sums = commande(
        "md5sum",
        &[
            "usr/libexec/gestalt-fido2/gestalt-fido2",
            "usr/libexec/gestalt-fido2/gd_fido2",
            "usr/libexec/gestalt-fido2/gd_fido2_auth",
            "usr/share/polkit-1/actions/org.gestalt-dynamics.sorry-dave-esc.policy",
            "usr/share/applications/sorry-dave-esc.desktop",
            "usr/share/doc/sorry-dave-esc/LIMITES.md",
        ],
        &root,
    )?;
    fs::write(root.join("DEBIAN/md5sums"), md5sums)?;
    fs::set_permissions(
        root.join("DEBIAN/md5sums"),
        fs::Permissions::from_mode(0o644),
    )?;
    let archive = "sorry-dave-esc_0.1.0~candidate007_amd64.deb";
    print!(
        "{}",
        commande(
            "dpkg-deb",
            &[
                "--root-owner-group",
                "-Zzstd",
                "-z3",
                "--threads-max=2",
                "--build",
                "debian/sorry-dave-esc",
                archive
            ],
            &dest
        )?
    );
    fs::write(
        dest.join("SHA256SUMS"),
        commande("sha256sum", &[archive], &dest)?,
    )?;
    Ok(())
}
fn main() {
    if let Err(e) = executer() {
        eprintln!("Assemblage DEB refusé ou incomplet : {e}");
        std::process::exit(1);
    }
}
