//! Doublure de test uniquement ; ne jamais distribuer avec le module.
//! Le nom de sa copie choisit le scénario. Aucun outil ni matériel réel utilisé.
use std::{
    env, fs,
    io::{self, Write},
    process::ExitCode,
    thread,
    time::Duration,
};

fn main() -> ExitCode {
    let executable = env::current_exe().expect("test executable path");
    let scenario = executable
        .file_stem()
        .and_then(|name| name.to_str())
        .unwrap_or("");
    if matches!(scenario, "fido2-token" | "pamu2fcfg" | "pamtester") {
        fs::write("executed", b"unexpected execution").expect("test execution marker");
        return ExitCode::from(99);
    }
    if env::args_os().skip(1).collect::<Vec<_>>() != ["-L"] {
        return ExitCode::from(99);
    }
    match scenario {
        "empty" => ExitCode::SUCCESS,
        "failure" => {
            eprint!("permission denied");
            ExitCode::FAILURE
        }
        "timeout" => {
            thread::sleep(Duration::from_secs(10));
            ExitCode::SUCCESS
        }
        "overflow" => {
            let mut stdout = io::stdout().lock();
            while stdout.write_all(&[b'x'; 4096]).is_ok() {}
            ExitCode::FAILURE
        }
        "untrusted" => {
            io::stdout()
                .write_all(b"/dev/hidraw0: test \"name\" \x1b[31m\n")
                .expect("write simulated device bytes");
            ExitCode::SUCCESS
        }
        _ => ExitCode::from(99),
    }
}
