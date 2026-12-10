#![forbid(unsafe_code)]
#![deny(warnings)]
use std::{
    collections::BTreeSet,
    fs,
    path::{Path, PathBuf},
};
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let arguments: Vec<String> = std::env::args().collect();
    if arguments.len() != 3 {
        return Err("Usage : selection-sources-debug LISTE_DWARF SORTIE_NUL".into());
    }
    let chemin = &arguments[1];
    let liste = fs::read(chemin)?;
    let mut fichiers = BTreeSet::<PathBuf>::new();
    for octets in liste.split(|b| *b == 0) {
        let nom = std::str::from_utf8(octets)?;
        if !(nom.starts_with("build/cargo-home/registry/src/")
            || nom.starts_with("build/qt64-target/"))
        {
            continue;
        }
        let p = Path::new(nom);
        if p.components()
            .any(|c| !matches!(c, std::path::Component::Normal(_)))
        {
            return Err(format!("Chemin source non relatif ou ambigu : {nom}").into());
        }
        if !p.is_file() {
            continue;
        }
        let ext = p.extension().and_then(|e| e.to_str()).unwrap_or("");
        if !["rs", "h", "hpp", "c", "cc", "cxx", "cpp", "S"].contains(&ext) {
            return Err(format!("Extension source inattendue : {nom}").into());
        }
        fichiers.insert(p.to_owned());
        if nom.starts_with("build/cargo-home/registry/src/") {
            let racine: PathBuf = p.components().take(6).collect();
            for entree in fs::read_dir(racine)? {
                let entree = entree?;
                let nom = entree.file_name();
                let nom = nom.to_string_lossy();
                if entree.path().is_file()
                    && (nom.starts_with("LICENSE")
                        || nom.starts_with("COPYING")
                        || nom == "Cargo.toml")
                {
                    fichiers.insert(entree.path());
                }
            }
        }
    }
    let mut sortie = Vec::new();
    for p in &fichiers {
        sortie.extend_from_slice(p.to_str().ok_or("Chemin non UTF8")?.as_bytes());
        sortie.push(0);
    }
    if fichiers.is_empty() {
        return Err("Aucune source sélectionnée : vérifier la racine et les chemins DWARF".into());
    }
    let mut sortie_fichier = fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&arguments[2])?;
    std::io::Write::write_all(&mut sortie_fichier, &sortie)?;
    println!(
        "{} fichiers sources réels et licences sélectionnés depuis DWARF",
        fichiers.len()
    );
    Ok(())
}
