//! Faux pamu2fcfg : uniquement dans le rootfs jetable du banc session.
#![forbid(unsafe_code)]
#![deny(warnings)]
use std::{env, fs, process::ExitCode};
fn main() -> ExitCode {
    if !matches!(
        fs::read_to_string("/etc/SORRY-DAVE-ROOTFS-FICTIF").as_deref(),
        Ok("test-only\n")
    ) {
        return ExitCode::from(99);
    }
    let args: Vec<_> = env::args().skip(1).collect();
    if env::current_exe()
        .expect("chemin fictif")
        .file_name()
        .is_some_and(|nom| nom == "fido2-token")
    {
        if args != ["-L"] {
            return ExitCode::from(99);
        }
        println!("/dev/hidraw-fictif: test-only key");
        return ExitCode::SUCCESS;
    }
    let expected = [
        "--username",
        "alice",
        "--origin",
        "pam://sorry-dave-esc",
        "--appid",
        "pam://sorry-dave-esc",
    ];
    if args.len() < 6
        || args[..6] != expected
        || args.len() > 7
        || (args.len() == 7 && args[6] != "--pin-verification")
    {
        return ExitCode::from(99);
    }
    let mode = fs::read_to_string("/run/fixture-mode").unwrap_or_default();
    if mode.trim() == "silent" {
        fs::write("/run/enroll-demarre", "attente contact fictif\n").unwrap();
        std::thread::sleep(std::time::Duration::from_secs(300));
        return ExitCode::FAILURE;
    }
    if mode.trim() == "error" {
        return ExitCode::FAILURE;
    }
    if mode.trim() == "malformed" {
        println!("alice:bad-record\ninjection:other");
        return ExitCode::SUCCESS;
    }
    let count = fs::read_to_string("/run/fixture-count")
        .unwrap_or_else(|_| "0".into())
        .trim()
        .parse::<usize>()
        .expect("compteur fictif");
    fs::write("/run/fixture-count", (count + 1).to_string()).expect("compteur fictif");
    let key = if count % 2 == 0 { "a2V5" } else { "YXV0cmU=" };
    let flags = if args.len() == 7 {
        "+presence+pin"
    } else {
        "+presence"
    };
    println!("alice:{key},cHVi,es256,{flags}");
    ExitCode::SUCCESS
}
