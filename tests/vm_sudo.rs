//! Qualification VM disposable only, orchestrated over loopback SSH.
#![forbid(unsafe_code)]
#![deny(warnings)]
use std::{
    fs,
    io::Write,
    process::{Command, Output, Stdio},
};
const PASSWORD: &str = "VM-fictif-2026-SorryDave!";
fn remote(user: &str, command: &str, input: &[u8]) -> Output {
    let mut child = Command::new("ssh")
        .args([
            "-F",
            "/dev/null",
            "-i",
            "/tmp/fido2-vm-key",
            "-p",
            "22264",
            "-o",
            "BatchMode=yes",
            "-o",
            "ConnectTimeout=5",
            "-o",
            "StrictHostKeyChecking=accept-new",
            "-o",
            "UserKnownHostsFile=/tmp/fido2-vm-known-hosts",
            &format!("{user}@127.0.0.1"),
            command,
        ])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    child.stdin.take().unwrap().write_all(input).unwrap();
    let out = child.wait_with_output().unwrap();
    assert!(!String::from_utf8_lossy(&out.stdout).contains(PASSWORD));
    assert!(!String::from_utf8_lossy(&out.stderr).contains(PASSWORD));
    out
}
fn root(command: &str, input: &[u8]) -> Vec<u8> {
    let out = remote("root", command, input);
    assert!(
        out.status.success(),
        "{command}: {}",
        String::from_utf8_lossy(&out.stderr)
    );
    out.stdout
}
fn sudo(password: &str, accepted: bool) {
    let out = remote(
        "alice",
        "/usr/bin/sudo -k -S -p 'VM-test-password: ' /usr/bin/id -u",
        format!("{password}\n{password}\n{password}\n").as_bytes(),
    );
    assert_eq!(
        out.status.success(),
        accepted,
        "sudo outcome: {}",
        String::from_utf8_lossy(&out.stderr)
    );
    if accepted {
        assert_eq!(out.stdout, b"0\n");
    } else {
        assert!(out.stdout.is_empty());
    }
}
fn main() {
    assert_eq!(
        root("/usr/bin/cat /sys/class/dmi/id/sys_vendor", b""),
        b"QEMU\n"
    );
    root(
        "/usr/bin/tee /etc/SORRY-DAVE-VM-QUALIFICATION",
        b"sorry-dave-debian12-qemu-qualification-2026-12-10\n",
    );
    // Refuse to overwrite any existing alice account: this test is single-run.
    assert!(
        !remote("root", "/usr/bin/getent passwd alice", b"")
            .status
            .success(),
        "alice already exists; inspect VM before rerun"
    );
    root(
        "/usr/sbin/useradd -m -u 1000 -G sudo -s /bin/bash alice",
        b"",
    );
    root(
        "/usr/sbin/chpasswd",
        format!("alice:{PASSWORD}\n").as_bytes(),
    );
    root(
        "/usr/bin/install -d -m 700 -o alice -g alice /home/alice/.ssh",
        b"",
    );
    root(
        "/usr/bin/tee /home/alice/.ssh/authorized_keys",
        &fs::read("/tmp/fido2-vm-key.pub").unwrap(),
    );
    root(
        "/usr/bin/chown alice:alice /home/alice/.ssh/authorized_keys",
        b"",
    );
    root("/usr/bin/chmod 600 /home/alice/.ssh/authorized_keys", b"");
    let before = root("/usr/bin/cat /etc/pam.d/sudo", b"");
    sudo(PASSWORD, true);
    sudo("incorrect", false);
    let direct = remote(
        "alice",
        "/usr/bin/env PKEXEC_UID=1000 /usr/libexec/gestalt-fido2/gd_fido2_auth --session",
        b"quit\n",
    );
    assert_eq!(direct.status.code(), Some(1));
    assert!(String::from_utf8_lossy(&direct.stdout).contains("\"status\":\"error\""));
    assert!(!String::from_utf8_lossy(&direct.stdout).contains("\"ready\""));
    let denied = remote(
        "alice",
        "/usr/bin/pkexec /usr/libexec/gestalt-fido2/gd_fido2_auth --session",
        b"quit\n",
    );
    assert!(!denied.status.success());
    assert!(!String::from_utf8_lossy(&denied.stdout).contains("\"ready\""));
    fs::create_dir_all("preuves/authentification/vm").unwrap();
    fs::write(
        "preuves/authentification/vm/refus-direct.jsonl",
        &direct.stdout,
    )
    .unwrap();
    fs::write(
        "preuves/authentification/vm/polkit-ssh-stderr.txt",
        &denied.stderr,
    )
    .unwrap();
    root(
        "/usr/bin/install -d -m 755 /etc/security/sorry-dave-esc",
        b"",
    );
    root("/usr/bin/tee /etc/security/sorry-dave-esc/touch.keys", b"alice:a2V5,axfR8uEsQkf4vOblY6RA8ncDfYEt6zOg9KE5RdiYwpZP40Li/hp/m47n60p8D54WK84zV2sxXs7LtkBoN79R9Q==,es256,+presence\n");
    let prepared = root("/root/sorry-dave-tests/vm_preparer_sudo", b"");
    let after = root("/usr/bin/cat /etc/pam.d/sudo", b"");
    assert_ne!(before, after);
    assert!(String::from_utf8_lossy(&after).contains("auth sufficient pam_u2f.so"));
    // Actual sudo service with real pam_u2f absent-device fallback to pam_unix.
    sudo(PASSWORD, true);
    sudo("incorrect", false);
    let restored = root(
        "/usr/bin/env PKEXEC_UID=1000 /usr/libexec/gestalt-fido2/gd_fido2_auth --restore-last",
        b"",
    );
    assert!(String::from_utf8_lossy(&restored).contains("\"status\":\"ok\""));
    assert_eq!(root("/usr/bin/cat /etc/pam.d/sudo", b""), before);
    sudo(PASSWORD, true);
    sudo("incorrect", false);
    fs::write("preuves/authentification/vm/sudo-avant.txt", before).unwrap();
    fs::write(
        "preuves/authentification/vm/sudo-configuration-test.txt",
        after,
    )
    .unwrap();
    fs::write(
        "preuves/authentification/vm/preparation-fixture.txt",
        prepared,
    )
    .unwrap();
    fs::write(
        "preuves/authentification/vm/restauration-helper.jsonl",
        restored,
    )
    .unwrap();
    println!(
        "VM: real sudo correct/incorrect passwords verified before, during absent-key rule and after helper rollback; SSH pkexec refused."
    );
}
