//! Pilote les anciens scénarios PTY avec le vrai ordre prompt/réponse.
#![forbid(unsafe_code)]
#![deny(warnings)]
use std::{
    io::{BufRead, BufReader, Read, Write},
    process::{Command, Stdio},
    sync::mpsc,
    thread,
    time::{Duration, Instant},
};

fn scenario(mode: &str) {
    let mut child = Command::new("build/enrolement-bin/enrolement_tests")
        .arg(mode)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("banc Ada PTY");
    // Garder le canal ouvert simule la GUI ; EOF signifie réellement annuler.
    let mut input = child.stdin.take().unwrap();
    let output = child.stdout.take().unwrap();
    let errors = child.stderr.take().unwrap();
    let (tx, rx) = mpsc::sync_channel(32);
    let reader = thread::spawn(move || {
        for line in BufReader::new(output).lines() {
            let line = line.expect("sortie PTY");
            assert!(line.len() < 16_384, "sortie de test bornée");
            if tx.send(line).is_err() {
                break;
            }
        }
    });
    let error_reader = thread::spawn(move || {
        let mut bytes = Vec::new();
        errors.take(16_385).read_to_end(&mut bytes).unwrap();
        bytes
    });
    let deadline = Instant::now() + Duration::from_secs(5);
    let mut prompts = 0;
    let mut completed = false;
    loop {
        while let Ok(line) = rx.try_recv() {
            assert!(!line.contains("1234"), "PIN fictif divulgué");
            if line.contains("\"event\":\"prompt\"") {
                prompts += 1;
                assert_eq!(prompts, 1, "une seule demande PIN attendue");
                let response = match mode {
                    "pin" => "response:1234\n",
                    "cancel" => "cancel\n",
                    _ => panic!("prompt inattendu dans {mode}"),
                };
                input.write_all(response.as_bytes()).unwrap();
                input.flush().unwrap();
            }
            completed |= line == format!("PTY synthetic {mode} passed");
        }
        if let Some(status) = child.try_wait().unwrap() {
            assert!(status.success(), "scénario {mode} en échec : {status}");
            break;
        }
        if Instant::now() >= deadline {
            child.kill().unwrap();
            child.wait().unwrap();
            panic!("délai externe du scénario {mode}");
        }
        thread::sleep(Duration::from_millis(5));
    }
    drop(input);
    reader.join().unwrap();
    for line in rx.try_iter() {
        assert!(!line.contains("1234"), "PIN fictif divulgué");
        completed |= line == format!("PTY synthetic {mode} passed");
    }
    assert!(
        error_reader.join().unwrap().is_empty(),
        "diagnostic PTY inattendu"
    );
    assert!(completed, "assertions Ada non atteintes pour {mode}");
    assert_eq!(prompts, usize::from(matches!(mode, "pin" | "cancel")));
    println!("PTY {mode} : assertions Ada, dialogue et absence de secret vérifiés.");
}

fn main() {
    for mode in ["touch", "pin", "cancel", "timeout", "overflow"] {
        scenario(mode);
    }
}
