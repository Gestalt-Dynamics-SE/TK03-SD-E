use std::fs;
use std::path::PathBuf;
use std::process::{Command, Output, Stdio};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::{Duration, Instant};

static NEXT: AtomicUsize = AtomicUsize::new(0);

struct Workspace(PathBuf);
impl Workspace {
    fn new() -> Self {
        let path = std::env::temp_dir().join(format!(
            "gd-fido2-test-{}-{}",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        ));
        fs::create_dir(&path).expect("create exclusive test directory");
        Self(path)
    }
}
impl Drop for Workspace {
    fn drop(&mut self) {
        fs::remove_dir_all(&self.0).expect("remove test directory");
    }
}

fn cli(args: &[&str]) -> Command {
    let binary = std::env::current_exe()
        .unwrap()
        .parent()
        .unwrap()
        .join("gd_fido2");
    let mut command = Command::new(binary);
    command
        .args(args)
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    command
}

fn run(mut command: Command) -> Output {
    let mut child = command.spawn().expect("start Ada executable");
    let start = Instant::now();
    loop {
        if child.try_wait().unwrap().is_some() {
            return child.wait_with_output().unwrap();
        }
        if start.elapsed() > Duration::from_secs(5) {
            child.kill().unwrap();
            let _ = child.wait();
            panic!("diagnostic exceeded five seconds");
        }
        std::thread::sleep(Duration::from_millis(10));
    }
}

// Compare the complete fixed-schema wire document, not isolated substrings.
// No JSON dependency or parser is needed for this closed set of observations.
fn validate_report(output: &Output) -> String {
    assert_eq!(output.status.code(), Some(3));
    assert!(output.stderr.is_empty());
    let text = String::from_utf8(output.stdout.clone()).unwrap();
    let normalized = text
        .replace("\"absent\"", "\"present\"")
        .replace("\"unknown\"", "\"present\"");
    assert_eq!(
        normalized,
        concat!(
            "{\"protocol_version\":1,\"module\":\"fido2\",\"command\":\"diagnose\",",
            "\"mode\":\"read_only\",\"status\":\"partial\",\"checks\":{",
            "\"os_release\":\"present\",\"pam_directory\":\"present\",",
            "\"fido2_token\":\"present\",\"pamu2fcfg\":\"present\",\"pamtester\":\"present\"},",
            "\"authentication\":\"not_tested\",\"password_fallback\":\"not_verified\",",
            "\"hardware\":\"not_tested\",\"changes_applied\":false}\n"
        )
    );
    text
}

#[test]
fn report_never_claims_authentication() {
    validate_report(&run(cli(&["diagnose", "--json"])));
}

#[test]
fn empty_path_and_no_state_creation() {
    let workspace = Workspace::new();
    let mut command = cli(&["--json"]);
    command
        .current_dir(&workspace.0)
        .env("PATH", "")
        .env("HOME", &workspace.0)
        .env("XDG_STATE_HOME", &workspace.0);
    let report = validate_report(&run(command));
    for name in ["fido2_token", "pamu2fcfg", "pamtester"] {
        assert!(report.contains(&format!("\"{name}\":\"absent\"")));
    }
    assert_eq!(fs::read_dir(&workspace.0).unwrap().count(), 0);
}

#[test]
fn discovered_programs_are_never_executed() {
    let workspace = Workspace::new();
    for name in ["fido2-token", "pamu2fcfg", "pamtester"] {
        let tool = workspace.0.join(name);
        fs::copy(outil_simule(), tool).expect("copy Rust test double");
    }
    let mut command = cli(&["--json"]);
    command.current_dir(&workspace.0).env("PATH", &workspace.0);
    let report = validate_report(&run(command));
    for name in ["fido2_token", "pamu2fcfg", "pamtester"] {
        assert!(report.contains(&format!("\"{name}\":\"present\"")));
    }
    assert!(!workspace.0.join("executed").exists());
}

#[test]
fn invalid_or_write_arguments_refused() {
    for args in [
        vec!["--json", "--apply"],
        vec!["--json", "--json"],
        vec!["--json", "--explain"],
        vec!["--json", "--help"],
        vec!["--json", "; touch injected"],
        vec!["--json", "diagnose", "diagnose"],
    ] {
        let result = run(cli(&args));
        assert_eq!(result.status.code(), Some(2));
        assert_eq!(
            String::from_utf8(result.stdout).unwrap(),
            concat!(
                "{\"protocol_version\":1,\"status\":\"error\",",
                "\"error\":\"invalid_arguments\",\"changes_applied\":false}\n"
            )
        );
    }
}

#[test]
fn help_only_without_diagnostic() {
    assert_eq!(run(cli(&["--help"])).status.code(), Some(0));
}

#[test]
fn guidance_reads_system_prerequisites() {
    let direct = run(cli(&[]));
    let guided = run(cli(&["--explain"]));
    assert_eq!(direct.status.code(), Some(3));
    assert_eq!(guided.status.code(), Some(3));
    assert!(
        String::from_utf8(direct.stdout)
            .unwrap()
            .contains("LECTURE SEULE")
    );
    assert!(
        String::from_utf8(guided.stdout)
            .unwrap()
            .contains("sans etre executes")
    );
}

fn outil_simule() -> PathBuf {
    std::env::current_exe()
        .unwrap()
        .parent()
        .unwrap()
        .join("outil_fido2_simule")
}

fn fixture(scenario: &str) -> String {
    let workspace = Workspace::new();
    let executable = workspace.0.join(scenario);
    fs::copy(outil_simule(), &executable).expect("copy Rust test double");
    let probe = std::env::current_exe()
        .unwrap()
        .parent()
        .unwrap()
        .join("inventory_probe");
    let mut command = Command::new(probe);
    command
        .arg(executable)
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    let result = run(command);
    assert!(result.status.success());
    assert!(result.stderr.is_empty());
    String::from_utf8(result.stdout).unwrap()
}

#[test]
fn inventory_empty_is_only_none_visible() {
    let result = fixture("empty");
    assert!(result.contains("\"inventory\":\"none_visible\""));
    assert!(result.contains("\"authentication\":\"not_tested\""));
}

#[test]
fn inventory_failure_is_not_absence() {
    let result = fixture("failure");
    assert!(result.contains("\"inventory\":\"tool_error\""));
    assert!(result.contains("\"status\":\"error\""));
}

#[test]
fn inventory_timeout_is_bounded() {
    let start = Instant::now();
    let result = fixture("timeout");
    assert!(start.elapsed() < Duration::from_secs(2));
    assert!(result.contains("\"inventory\":\"timeout\""));
}

#[test]
fn inventory_output_is_bounded() {
    let result = fixture("overflow");
    assert!(result.contains("\"inventory\":\"output_limit\""));
    assert!(result.len() < 1024);
}

#[test]
fn inventory_escapes_untrusted_bytes() {
    let result = fixture("untrusted");
    assert!(result.contains("\"inventory\":\"devices_reported\""));
    assert!(result.contains("\\\"name\\\""));
    assert!(result.contains("\\u001b[31m\\u000a"));
    assert!(!result.contains('\u{1b}'));
}
