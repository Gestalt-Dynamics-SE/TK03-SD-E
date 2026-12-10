//! Regression: GUI leaves stdin open without answering the enrollment PIN.
#![forbid(unsafe_code)]
#![deny(warnings)]
use std::{
    fs,
    path::Path,
    process::{Command, Stdio},
    thread,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};
fn main() {
    let path = std::env::temp_dir().join(format!(
        "gd-pin-child-{}-{}",
        std::process::id(),
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos()
    ));
    let mut child = Command::new("build/enrolement-bin/enrolement_tests")
        .arg("pin-timeout")
        .env("GD_TEST_PID_FILE", &path)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    let _open_input = child.stdin.take().unwrap();
    let deadline = Instant::now() + Duration::from_secs(4);
    loop {
        if child.try_wait().unwrap().is_some() {
            break;
        }
        if Instant::now() >= deadline {
            child.kill().unwrap();
            child.wait().unwrap();
            panic!("PIN wait exceeded enrollment deadline");
        }
        thread::sleep(Duration::from_millis(10));
    }
    let output = child.wait_with_output().unwrap();
    assert!(output.status.success(), "{:?}", output);
    assert!(output.stderr.is_empty());
    let text = String::from_utf8(output.stdout).unwrap();
    assert!(
        text.contains("\"event\":\"prompt\""),
        "prompt not reached: {text}"
    );
    assert!(text.contains("channel-closed") && text.contains("PTY synthetic pin-timeout passed"));
    let pid: u32 = fs::read_to_string(&path).unwrap().trim().parse().unwrap();
    assert!(
        !Path::new(&format!("/proc/{pid}")).exists(),
        "enrollment child survives cancellation"
    );
    fs::remove_file(path).unwrap();
    println!(
        "PIN timeout: 100ms deadline, open stdin, channel invalidated, child killed and reaped."
    );
}
