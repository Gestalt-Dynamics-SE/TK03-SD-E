//! Lance uniquement le banc PAM fictif et vérifie sorties et piles ELF.
#![forbid(unsafe_code)]
#![deny(warnings)]
use std::{env, process::Command};

fn main() {
    let arguments: Vec<_> = env::args_os().collect();
    assert_eq!(
        arguments.len(),
        3,
        "usage : conversation_sorties BANC MODULE_FICTIF"
    );
    for fichier in &arguments[1..] {
        let elf = Command::new("readelf")
            .args(["-W", "-l"])
            .arg(fichier)
            .env("LC_ALL", "C")
            .output()
            .expect("lecture des en-tetes ELF");
        assert!(
            elf.status.success() && elf.stderr.is_empty(),
            "inspection ELF echouee"
        );
        let texte = String::from_utf8(elf.stdout).expect("rapport ELF UTF8");
        let piles: Vec<_> = texte
            .lines()
            .filter(|ligne| ligne.contains("GNU_STACK"))
            .collect();
        assert_eq!(piles.len(), 1, "declaration GNU_STACK absente ou ambigue");
        assert!(
            !piles[0]
                .split_whitespace()
                .any(|mot| matches!(mot, "RWE" | "RE" | "E")),
            "pile executable interdite"
        );
    }
    let resultat = Command::new(&arguments[1])
        .arg(&arguments[2])
        .output()
        .expect("lancement du banc PAM fictif");
    for flux in [&resultat.stdout, &resultat.stderr] {
        let texte = String::from_utf8_lossy(flux);
        assert!(
            !texte.contains("FICTIF-PIN-89731") && !texte.contains("fictif-identifiant"),
            "reponse de conversation divulguee dans une sortie"
        );
    }
    assert!(
        resultat.status.success(),
        "banc PAM fictif en echec : {}",
        String::from_utf8_lossy(&resultat.stderr)
    );
    assert!(
        resultat.stderr.is_empty(),
        "diagnostic inattendu du banc fictif"
    );
    let sortie = String::from_utf8(resultat.stdout).expect("rapport tests UTF8");
    assert!(sortie.contains("assertions reussies"), "banc non execute");
    print!("{sortie}");
    println!("Sorties sans secret fictif ; piles ELF non executables.");
}
