#![forbid(unsafe_code)]
#![deny(warnings)]
use std::io::Write;
use std::process::{Command, Stdio};
fn run(input: &[u8], expected: &str) {
    let mut child = Command::new("build/dialogue-bin/dialogue_scenarios")
        .stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::piped())
        .spawn().expect("fixture Ada");
    child.stdin.take().unwrap().write_all(input).expect("input");
    let output = child.wait_with_output().expect("finish");
    assert!(output.status.success());
    assert!(output.stderr.is_empty());
    let text = String::from_utf8(output.stdout).expect("UTF8");
    assert_eq!(text, format!("{{\"event\":\"prompt\",\"text\":\"Secret fictif\",\"secret\":true}}\n{expected}"));
}
fn main() {
    run(b"response:synthetic-secret\nstatus\n", "accepted 16\nnext-status\n");
    run(b"response:\nstatus\n", "accepted 0\nnext-status\n");
    run(b"cancel\nstatus\n", "cancelled 0\nnext-status\n");
    run(format!("response:{}\nstatus\n", "s".repeat(1024)).as_bytes(), "accepted 1024\nnext-status\n");
    run(format!("response:{}\nstatus\n", "s".repeat(1025)).as_bytes(), "cancelled 0\nclosed\n");
    run(format!("response:{}status\nstatus\n", "s".repeat(1091)).as_bytes(), "cancelled 0\nclosed\n");
    run(b"response:abc\0def\nstatus\n", "cancelled 0\nclosed\n");
    run(b"unexpected\nstatus\n", "cancelled 0\nclosed\n");
    run(b"", "cancelled 0\nclosed\n");
    println!("Dialogue: 9 pipe scenarios passed, responses absent from output.");
}
