//! Banc du helper réel exclusivement dans une racine bwrap jetable.
use serde_json::Value;
use std::{
    env, fs,
    io::{BufRead, BufReader, Read, Write},
    os::unix::fs::{PermissionsExt, symlink},
    path::{Path, PathBuf},
    process::{Child, ChildStdin, Command, Stdio},
    sync::mpsc::{self, Receiver},
    thread,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

const PASSWORD: &str = "MOT-DE-PASSE-FICTIF-9347";
const SUDO: &str = "#%PAM-1.0\nauth include common-auth\naccount include common-account\nsession include common-session\npassword include common-password\n";
const COMMON: &str = "auth required pam_unix.so\n";

struct Rootfs {
    path: PathBuf,
}
impl Rootfs {
    fn new(helper: &Path, module: &Path, outil: &Path, real: bool) -> Self {
        let stamp = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let path =
            env::temp_dir().join(format!("sorry-dave-session-{}-{stamp}", std::process::id()));
        fs::create_dir(&path).unwrap();
        fs::set_permissions(&path, fs::Permissions::from_mode(0o700)).unwrap();
        for directory in [
            "etc/pam.d",
            "etc/security",
            "etc/selinux",
            "usr/bin",
            "usr/lib64",
            "usr/lib",
            "var/lib",
            "run",
            "tmp",
            "proc",
            "dev",
            "fixture-modules",
        ] {
            fs::create_dir_all(path.join(directory)).unwrap();
        }
        symlink("usr/lib64", path.join("lib64")).unwrap();
        symlink("usr/lib", path.join("lib")).unwrap();
        let result = Self { path };
        result.write("etc/SORRY-DAVE-ROOTFS-FICTIF", "test-only\n");
        result.write(
            "etc/passwd",
            "root:x:0:0:Fictif:/root:/bin/false\nalice:x:1000:1000:Fictif:/home/alice:/bin/false\n",
        );
        result.write("etc/group", "root:x:0:\nalice:x:1000:\n");
        result.write(
            "etc/nsswitch.conf",
            "passwd: files\ngroup: files\nshadow: files\n",
        );
        result.write("etc/pam.d/sudo", SUDO);
        result.write("etc/pam.d/common-auth", COMMON);
        result.write("etc/pam.d/common-account", "account required pam_unix.so\n");
        result.write(
            "etc/pam.d/common-session",
            "session required pam_permit.so\n",
        );
        result.write(
            "etc/pam.d/common-password",
            "password required pam_unix.so\n",
        );
        fs::copy(helper, result.path.join("usr/bin/gd_fido2_auth")).unwrap();
        if !real {
            for name in ["pamu2fcfg", "fido2-token"] {
                fs::copy(outil, result.path.join("usr/bin").join(name)).unwrap();
            }
        }
        for name in ["pam_unix.so", "pam_u2f.so", "pam_permit.so"] {
            let source = if real {
                Path::new("/usr/lib64/security").join(name)
            } else {
                module.to_path_buf()
            };
            fs::copy(source, result.path.join("fixture-modules").join(name)).unwrap();
        }
        println!(
            "Racine fictive conservée pour preuve : {}",
            result.path.display()
        );
        result
    }
    fn write(&self, relative: &str, text: &str) {
        fs::write(self.path.join(relative), text).unwrap();
    }
    fn read(&self, relative: &str) -> String {
        fs::read_to_string(self.path.join(relative)).unwrap()
    }
    fn absent(&self, relative: &str) {
        assert!(
            !self.path.join(relative).exists(),
            "fichier inattendu : {relative}"
        );
    }
    fn start(&self, restore: bool) -> Session {
        Session::spawn(self.command(restore))
    }
    fn command(&self, restore: bool) -> Command {
        let mut command = Command::new("/usr/bin/bwrap");
        command
            .env_clear()
            .args([
                "--unshare-all",
                "--uid",
                "0",
                "--gid",
                "0",
                "--new-session",
                "--die-with-parent",
                "--bind",
            ])
            .arg(&self.path)
            .arg("/")
            .args(["--ro-bind", "/usr/lib64", "/usr/lib64", "--ro-bind"])
            .arg(self.path.join("fixture-modules"))
            .arg("/usr/lib64/security")
            .args([
                "--ro-bind",
                "/etc/selinux",
                "/etc/selinux",
                "--proc",
                "/proc",
                "--dev",
                "/dev",
                "--chdir",
                "/",
                "--setenv",
                "PKEXEC_UID",
                "1000",
                "--setenv",
                "LC_ALL",
                "C",
                "--setenv",
                "PATH",
                "/usr/bin",
                "/usr/bin/gd_fido2_auth",
            ])
            .arg(if restore {
                "--restore-last"
            } else {
                "--session"
            })
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped());
        command
    }
}

struct Session {
    child: Child,
    input: ChildStdin,
    events: Receiver<Value>,
    errors: Option<thread::JoinHandle<Vec<u8>>>,
    reader: Option<thread::JoinHandle<()>>,
    transcript: Vec<Value>,
}
impl Session {
    fn spawn(mut command: Command) -> Self {
        let mut child = command.spawn().expect("lancement bwrap");
        let input = child.stdin.take().unwrap();
        let stdout = child.stdout.take().unwrap();
        let mut stderr = child.stderr.take().unwrap();
        let errors = thread::spawn(move || {
            let mut data = Vec::new();
            stderr.read_to_end(&mut data).unwrap();
            data
        });
        let (tx, events) = mpsc::channel();
        let reader = thread::spawn(move || {
            for line in BufReader::new(stdout).lines() {
                let line = line.expect("lecture protocole");
                fido2_client_ada::session_auth::parse_event(line.as_bytes())
                    .expect("contrat du vrai client Rust");
                assert!(
                    !line.contains(PASSWORD),
                    "secret fictif dans protocole sortie"
                );
                let event: Value = serde_json::from_str(&line).expect("JSONL valide");
                if tx.send(event).is_err() {
                    break;
                }
            }
        });
        Self {
            child,
            input,
            events,
            errors: Some(errors),
            reader: Some(reader),
            transcript: Vec::new(),
        }
    }
    fn event(&mut self) -> Value {
        let event = self
            .events
            .recv_timeout(Duration::from_secs(15))
            .unwrap_or_else(|error| {
                panic!(
                    "evenement absent : {error}; derniers evenements {:?}",
                    self.transcript
                );
            });
        self.transcript.push(event.clone());
        event
    }
    fn ready(&mut self) {
        let event = self.event();
        assert_eq!(event["event"], "ready", "session non autorisee : {event}");
    }
    fn send(&mut self, command: &str) {
        self.transcript
            .push(serde_json::json!({"event": "test_command", "text":
            if command.starts_with("response:") { "response:<masquee>" } else { command }}));
        writeln!(self.input, "{command}").unwrap();
        self.input.flush().unwrap();
    }
    fn result(&mut self, answer: Option<&str>) -> (Value, Option<String>) {
        let mut plan = None;
        loop {
            let event = self.event();
            match event["event"].as_str() {
                Some("prompt") => self.send(
                    &answer.map_or_else(|| "cancel".into(), |text| format!("response:{text}")),
                ),
                Some("plan") => plan = Some(event["plan"].as_str().expect("jeton plan").into()),
                Some("result") => return (event, plan),
                Some("state" | "info") => (),
                _ => panic!("evenement inattendu : {event}"),
            }
        }
    }
    fn command(&mut self, command: &str, answer: Option<&str>, expected: &str) -> Option<String> {
        self.send(command);
        let (event, plan) = self.result(answer);
        assert_eq!(
            event["status"],
            expected,
            "commande {command} : {event}; trace {:?}",
            &self.transcript[self.transcript.len().saturating_sub(18)..]
        );
        // Les mutations adverses suivent immédiatement result ; aucune attente
        // ne doit masquer une publication prématurée du résultat terminal.
        plan
    }
    fn plan(&mut self) -> String {
        self.command("plan touch", None, "ok")
            .expect("plan retourne")
    }
    fn proofs(&mut self) {
        self.command("test-key touch", None, "ok");
        self.command("test-password", Some(PASSWORD), "ok");
    }
    fn finish(&mut self, quit: bool) {
        self.finish_code(quit, 0);
    }
    fn finish_code(&mut self, quit: bool, expected: i32) {
        if quit {
            self.send("quit");
        }
        let deadline = Instant::now() + Duration::from_secs(10);
        loop {
            if let Some(status) = self.child.try_wait().unwrap() {
                assert_eq!(status.code(), Some(expected), "session exit {status}");
                break;
            }
            assert!(Instant::now() < deadline, "session ne termine pas");
            thread::sleep(Duration::from_millis(10));
        }
        let errors = self.errors.take().unwrap().join().unwrap();
        self.reader
            .take()
            .unwrap()
            .join()
            .expect("validation du protocole et absence de secret");
        assert!(
            !String::from_utf8_lossy(&errors).contains(PASSWORD),
            "secret fictif stderr"
        );
        assert!(
            errors.is_empty(),
            "stderr session : {}",
            String::from_utf8_lossy(&errors)
        );
        assert!(
            matches!(
                self.events.recv_timeout(Duration::from_secs(1)),
                Err(mpsc::RecvTimeoutError::Disconnected)
            ),
            "evenement supplementaire apres resultat terminal"
        );
        let commands = self
            .transcript
            .iter()
            .filter(|event| {
                event["event"] == "test_command"
                    && event["text"] != "quit"
                    && event["text"] != "response:<masquee>"
                    && event["text"] != "cancel"
            })
            .count();
        let results = self
            .transcript
            .iter()
            .filter(|event| event["event"] == "result")
            .count();
        assert_eq!(
            results,
            commands.max(1),
            "un seul resultat terminal par commande"
        );
    }
    fn interrupt(&mut self) {
        self.child.kill().expect("interruption du namespace fictif");
        self.child.wait().unwrap();
        let errors = self.errors.take().unwrap().join().unwrap();
        self.reader
            .take()
            .unwrap()
            .join()
            .expect("validation du protocole interrompu");
        assert!(!String::from_utf8_lossy(&errors).contains(PASSWORD));
    }
}
impl Drop for Session {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

fn main() {
    let arguments: Vec<_> = env::args_os().collect();
    assert!(
        arguments.len() == 4 || (arguments.len() == 3 && arguments[2] == "--real-pam"),
        "usage : session-rootfs-tests HELPER MODULE_PAM_FICTIF OUTIL_RUST_FICTIF | HELPER --real-pam"
    );
    let root = Rootfs::new(
        Path::new(&arguments[1]),
        arguments.get(2).map_or(Path::new(""), Path::new),
        arguments.get(3).map_or(Path::new(""), Path::new),
        arguments.len() == 3,
    );
    if arguments.len() == 3 {
        real_pam(&root);
        return;
    }
    let mut no_history = root.start(true);
    let (event, _) = no_history.result(None);
    assert_eq!(
        event["status"], "error",
        "absence historique non refusee : {event}"
    );
    no_history.finish_code(false, 1);
    let mut limit = root.start(false);
    limit.ready();
    assert_eq!(limit.event()["event"], "state");
    for _ in 0..128 {
        limit.send("status");
        let (event, _) = limit.result(None);
        assert_eq!(event["status"], "ok");
    }
    limit.send("status");
    let (event, _) = limit.result(None);
    assert_eq!(event["status"], "error");
    assert!(event.to_string().contains("Limite de session atteinte"));
    limit.finish(false);
    assert!(matches!(
        limit.events.recv_timeout(Duration::from_secs(1)),
        Err(mpsc::RecvTimeoutError::Disconnected)
    ));
    let mut session = root.start(false);
    session.ready();
    session.send("cancel");
    // A late cancellation is idle no-op, without a second terminal result.
    session.command("status", None, "ok");
    session.command("commande-interdite", None, "error");
    let plan = session.plan();
    assert_eq!(root.read("etc/pam.d/sudo"), SUDO);
    session.command(&format!("apply {plan}"), None, "error");
    assert_eq!(root.read("etc/pam.d/sudo"), SUDO);
    root.write("run/fixture-mode", "malformed\n");
    session.command("enroll touch", None, "error");
    root.absent("etc/security/sorry-dave-esc/touch.keys");
    root.write("run/fixture-mode", "normal\n");
    session.command("enroll touch", None, "ok");
    assert!(
        root.read("etc/security/sorry-dave-esc/touch.keys")
            .starts_with("alice:")
    );
    session.command("test-password", None, "error");
    root.absent("etc/pam.d/sorry-dave-esc-test");
    session.proofs();
    let plan = session.plan();
    root.write(
        "etc/pam.d/common-auth",
        &format!("{COMMON}# modification exterieure\n"),
    );
    session.command(&format!("apply {plan}"), Some(PASSWORD), "error");
    assert_eq!(root.read("etc/pam.d/sudo"), SUDO);
    root.write("etc/pam.d/common-auth", COMMON);
    session.proofs();
    let plan = session.plan();
    root.write(
        "etc/pam.d/common-account",
        "account required pam_unix.so\n# modification externe\n",
    );
    session.command(&format!("apply {plan}"), Some(PASSWORD), "error");
    assert_eq!(root.read("etc/pam.d/sudo"), SUDO);
    root.write("etc/pam.d/common-account", "account required pam_unix.so\n");
    session.proofs();
    let plan = session.plan();
    session.command(&format!("apply {plan}"), Some(PASSWORD), "partial");
    assert!(root.read("etc/pam.d/sudo").contains("pam_u2f.so"));
    root.absent("etc/pam.d/sorry-dave-esc-test");
    let head_before = root.read("var/lib/sorry-dave-esc/transactions/HEAD");
    let journal_before = fs::read_dir(root.path.join("var/lib/sorry-dave-esc/transactions"))
        .unwrap()
        .count();
    let sudo_before = root.read("etc/pam.d/sudo");
    assert!(
        session.command("plan touch", None, "ok").is_none(),
        "un profil deja applique ne doit pas produire de nouveau plan"
    );
    assert_eq!(
        root.read("var/lib/sorry-dave-esc/transactions/HEAD"),
        head_before,
        "la replanification ne doit pas remplacer la restauration precedente"
    );
    assert_eq!(
        fs::read_dir(root.path.join("var/lib/sorry-dave-esc/transactions"))
            .unwrap()
            .count(),
        journal_before,
        "aucune nouvelle transaction no-op"
    );
    assert_eq!(root.read("etc/pam.d/sudo"), sudo_before);
    session.command("rollback", None, "ok");
    assert_eq!(root.read("etc/pam.d/sudo"), SUDO);
    let comment = format!("# {}\n", "\"\\".repeat(100));
    let large_source = format!("{}{SUDO}", comment.repeat(300));
    let small_after = session
        .transcript
        .iter()
        .rev()
        .find(|event| event["event"] == "plan")
        .unwrap()["text"]
        .as_str()
        .unwrap()
        .split_once("\n--- Après ---\n")
        .unwrap()
        .1
        .to_owned();
    assert!((60_000..65_536).contains(&large_source.len()));
    assert!(large_source.lines().all(|line| line.len() <= 4096));
    let head_before_plan = root.read("var/lib/sorry-dave-esc/transactions/HEAD");
    root.write("etc/pam.d/sudo", &large_source);
    session.plan();
    let large_event = session
        .transcript
        .iter()
        .rev()
        .find(|event| event["event"] == "plan")
        .unwrap();
    let text = large_event["text"].as_str().unwrap();
    let (_, contents) = text.split_once("--- Avant ---\n").unwrap();
    let (before, after) = contents.split_once("\n--- Après ---\n").unwrap();
    assert_eq!(before, large_source);
    assert_eq!(after, format!("{}{small_after}", comment.repeat(300)));
    assert_eq!(after.matches(&comment).count(), 300);
    assert!(after.contains("auth sufficient pam_u2f.so"));
    assert!(after.ends_with("password include common-password\n"));
    assert_eq!(root.read("etc/pam.d/sudo"), large_source);
    assert_eq!(
        root.read("var/lib/sorry-dave-esc/transactions/HEAD"),
        head_before_plan
    );
    fs::write(
        root.path.join("plan-large.json"),
        serde_json::to_vec(large_event).unwrap(),
    )
    .unwrap();
    root.write("etc/pam.d/sudo", SUDO);
    session.proofs();
    let plan = session.plan();
    session.command(&format!("apply {plan}"), Some("incorrect"), "error");
    assert_eq!(
        root.read("etc/pam.d/sudo"),
        SUDO,
        "retour arriere automatique requis"
    );
    root.absent("etc/pam.d/sorry-dave-esc-test");
    session.proofs();
    let plan = session.plan();
    let key_before = root.read("etc/security/sorry-dave-esc/touch.keys");
    root.write(
        "etc/security/sorry-dave-esc/touch.keys",
        &format!("{key_before}# changement\n"),
    );
    session.command(&format!("apply {plan}"), Some(PASSWORD), "error");
    assert_eq!(root.read("etc/pam.d/sudo"), SUDO);
    root.write("etc/security/sorry-dave-esc/touch.keys", &key_before);
    session.proofs();
    let plan = session.plan();
    fs::set_permissions(
        root.path.join("etc/security/sorry-dave-esc/touch.keys"),
        fs::Permissions::from_mode(0o640),
    )
    .unwrap();
    session.command(&format!("apply {plan}"), Some(PASSWORD), "error");
    assert_eq!(root.read("etc/pam.d/sudo"), SUDO);
    fs::set_permissions(
        root.path.join("etc/security/sorry-dave-esc/touch.keys"),
        fs::Permissions::from_mode(0o644),
    )
    .unwrap();
    session.proofs();
    let plan = session.plan();
    session.command(&format!("apply {plan}"), Some(PASSWORD), "partial");
    session.finish(true);
    fs::write(
        root.path.join("transcript-session.json"),
        serde_json::to_vec_pretty(&session.transcript).unwrap(),
    )
    .unwrap();
    let mut restore = root.start(true);
    let (event, _) = restore.result(None);
    assert_eq!(
        event["status"], "ok",
        "restauration nouvelle session : {event}"
    );
    restore.finish(false);
    assert_eq!(
        root.read("etc/pam.d/sudo"),
        SUDO,
        "restauration durable apres processus"
    );
    assert_eq!(
        root.read("etc/security/sorry-dave-esc/touch.keys"),
        key_before
    );
    let mut conflict = root.start(false);
    conflict.ready();
    conflict.proofs();
    let plan = conflict.plan();
    conflict.command(&format!("apply {plan}"), Some(PASSWORD), "partial");
    let applied = root.read("etc/pam.d/sudo");
    let external = format!("{applied}# modification concurrente\n");
    root.write("etc/pam.d/sudo", &external);
    conflict.command("rollback", None, "error");
    assert_eq!(
        root.read("etc/pam.d/sudo"),
        external,
        "ne pas ecraser changement exterieur"
    );
    root.write("etc/pam.d/sudo", &applied);
    conflict.command("rollback", None, "ok");
    assert_eq!(root.read("etc/pam.d/sudo"), SUDO);
    conflict.finish(true);

    let mut interrupted = root.start(false);
    interrupted.ready();
    interrupted.send("test-password");
    loop {
        if interrupted.event()["event"] == "prompt" {
            break;
        }
    }
    assert!(root.path.join("etc/pam.d/sorry-dave-esc-test").exists());
    interrupted.interrupt();
    let mut blocked = root.start(false);
    blocked.ready();
    let interrupted_head = root.read("var/lib/sorry-dave-esc/transactions/HEAD");
    let enrollment_count = root.read("run/fixture-count");
    let interrupted_keys = root.read("etc/security/sorry-dave-esc/touch.keys");
    blocked.command("enroll touch", None, "error");
    assert_eq!(
        root.read("run/fixture-count"),
        enrollment_count,
        "Aucun outil d'enrôlement ne doit démarrer avant la récupération"
    );
    assert_eq!(
        root.read("etc/security/sorry-dave-esc/touch.keys"),
        interrupted_keys
    );
    assert_eq!(
        root.read("var/lib/sorry-dave-esc/transactions/HEAD"),
        interrupted_head
    );
    blocked.command("test-password", Some(PASSWORD), "error");
    blocked.finish(true);
    let mut recover = root.start(true);
    let (event, _) = recover.result(None);
    assert_eq!(event["status"], "ok", "reprise test interrompu : {event}");
    recover.finish(false);
    root.absent("etc/pam.d/sorry-dave-esc-test");
    assert_eq!(root.read("etc/pam.d/sudo"), SUDO);
    cancellation_native(&root);
    let evidence = serde_json::json!({
        "scope": "rootfs fictif, aucune qualification reelle",
        "no_history": no_history.transcript,
        "command_limit": limit.transcript,
        "session": session.transcript, "restoration": restore.transcript,
        "conflict": conflict.transcript, "interruption": interrupted.transcript,
        "blocked": blocked.transcript, "recovery": recover.transcript
    });
    fs::write(
        root.path.join("transcript-session.json"),
        serde_json::to_vec_pretty(&evidence).unwrap(),
    )
    .unwrap();
    println!(
        "Session helper dans rootfs : plan, preuves fictives, refus, application, rollback automatique et restauration interprocessus vérifiés."
    );
    println!("Aucune qualification matérielle, Polkit ou authentification réelle.");
}

fn real_pam(root: &Rootfs) {
    // No fixture PAM or simulated enrollment tool exists on this branch.
    fs::copy(
        "/usr/bin/unix_chkpwd",
        root.path.join("usr/bin/unix_chkpwd"),
    )
    .unwrap();
    let mut hash = Command::new("/usr/bin/openssl")
        .args(["passwd", "-6", "-stdin"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    writeln!(hash.stdin.take().unwrap(), "{PASSWORD}").unwrap();
    let hashed = hash.wait_with_output().unwrap();
    assert!(hashed.status.success() && hashed.stderr.is_empty());
    let hashed = String::from_utf8(hashed.stdout).unwrap();
    let shadow = format!(
        "root:!:20000:0:99999:7:::\nalice:{}:20000:0:99999:7:::\n",
        hashed.trim()
    );
    root.write("etc/shadow", &shadow);
    fs::set_permissions(
        root.path.join("etc/shadow"),
        fs::Permissions::from_mode(0o600),
    )
    .unwrap();
    // Actual pam_unix verifies the synthetic account's hash through libpam.
    let mut session = root.start(false);
    session.ready();
    session.command("test-password", Some(PASSWORD), "ok");
    root.absent("etc/pam.d/sorry-dave-esc-test");
    session.command("test-password", Some("incorrect"), "error");
    session.command("test-password", None, "error");
    // Expired account must fail even with a correct password.
    root.write("etc/shadow", &shadow.replace(":99999:7:::", ":99999:7::1:"));
    session.command("test-password", Some(PASSWORD), "error");
    root.write("etc/shadow", &shadow);
    session.command("test-password", Some(PASSWORD), "ok");
    fs::create_dir_all(root.path.join("etc/security/sorry-dave-esc")).unwrap();
    // P-256 generator coordinates x || y (64 bytes): a valid public point,
    // deliberately not associated with any attached authenticator.
    root.write(
        "etc/security/sorry-dave-esc/touch.keys",
        "alice:a2V5,axfR8uEsQkf4vOblY6RA8ncDfYEt6zOg9KE5RdiYwpZP40Li/hp/m47n60p8D54WK84zV2sxXs7LtkBoN79R9Q==,es256,+presence\n",
    );
    session.send("test-key touch");
    let (failure, _) = session.result(None);
    assert_eq!(failure["status"], "error");
    let diagnostic = failure["text"].as_str().expect("diagnostic PAM");
    assert!(
        diagnostic.contains("code PAM 7")
            && diagnostic.contains("authentification non validée")
            && diagnostic.contains("compte non validé"),
        "Le refus du module natif doit parvenir au client sans faux succès : {failure}"
    );
    root.absent("etc/pam.d/sorry-dave-esc-test");
    let plan = session.plan();
    session.command(&format!("apply {plan}"), Some(PASSWORD), "error");
    assert_eq!(root.read("etc/pam.d/sudo"), SUDO);
    session.finish(true);
    let mut interrupted = root.start(false);
    interrupted.ready();
    interrupted.send("test-password");
    loop {
        if interrupted.event()["event"] == "prompt" {
            break;
        }
    }
    assert!(root.path.join("etc/pam.d/sorry-dave-esc-test").exists());
    interrupted.interrupt();
    let mut recover = root.start(true);
    assert_eq!(recover.result(None).0["status"], "ok");
    recover.finish(false);
    root.absent("etc/pam.d/sorry-dave-esc-test");
    assert_eq!(root.read("etc/pam.d/sudo"), SUDO);
    fs::write(
        root.path.join("transcript-real-pam.json"),
        serde_json::to_vec_pretty(&serde_json::json!({"session": session.transcript, "interruption": interrupted.transcript, "recovery": recover.transcript})).unwrap(),
    )
    .unwrap();
    println!(
        "Modules PAM réels : mot de passe correct, incorrect, annulé, compte expiré, absence de clé et application sans preuve vérifiés."
    );
    println!("Aucune clé physique ni authentification Polkit ou sudo réel qualifiée.");
}

fn await_marker(path: &Path) {
    let end = Instant::now() + Duration::from_secs(5);
    while !path.exists() {
        assert!(Instant::now() < end, "module silencieux non démarré");
        thread::sleep(Duration::from_millis(10));
    }
}

fn descendants(pid: u32) -> Vec<u32> {
    let mut found = Vec::new();
    let children =
        fs::read_to_string(format!("/proc/{pid}/task/{pid}/children")).unwrap_or_default();
    for child in children.split_whitespace() {
        let child: u32 = child.parse().unwrap();
        found.push(child);
        found.extend(descendants(child));
    }
    found
}

fn cancellation_native(root: &Rootfs) {
    root.write("run/pam-silencieux", "fixture uniquement\n");
    let mut session = root.start(false);
    session.ready();
    session.send("test-password");
    await_marker(&root.path.join("run/pam-demarre"));
    let workers: Vec<_> = descendants(session.child.id())
        .into_iter()
        .filter(|pid| {
            fs::read(format!("/proc/{pid}/cmdline"))
                .unwrap_or_default()
                .split(|byte| *byte == 0)
                .any(|arg| arg == b"--pam-worker")
        })
        .collect();
    assert_eq!(workers.len(), 1, "un unique worker natif observé");
    session.send("cancel");
    let (result, _) = session.result(None);
    assert_eq!(result["status"], "error");
    assert!(result["text"].as_str().unwrap().contains("annulé"));
    for pid in workers {
        assert!(
            !Path::new(&format!("/proc/{pid}")).exists(),
            "worker non récolté avant résultat"
        );
    }
    root.absent("etc/pam.d/sorry-dave-esc-test");
    assert_eq!(root.read("etc/pam.d/sudo"), SUDO);
    session.command("status", None, "ok");
    session.finish(true);
    fs::remove_file(root.path.join("run/pam-demarre")).unwrap();

    // Close all GUI pipes during the same silent native call, not only stdin.
    let mut raw = root.command(false).spawn().unwrap();
    let mut input = raw.stdin.take().unwrap();
    writeln!(input, "test-password").unwrap();
    input.flush().unwrap();
    await_marker(&root.path.join("run/pam-demarre"));
    let children = descendants(raw.id());
    drop(raw.stdout.take());
    drop(raw.stderr.take());
    drop(input);
    let end = Instant::now() + Duration::from_secs(5);
    while raw.try_wait().unwrap().is_none() {
        assert!(Instant::now() < end, "fermeture GUI sans terminaison");
        thread::sleep(Duration::from_millis(10));
    }
    for pid in children {
        assert!(
            !Path::new(&format!("/proc/{pid}")).exists(),
            "processus non récolté après EOF"
        );
    }
    root.absent("etc/pam.d/sorry-dave-esc-test");
    assert_eq!(root.read("etc/pam.d/sudo"), SUDO);
    fs::remove_file(root.path.join("run/pam-silencieux")).unwrap();
    fs::remove_file(root.path.join("run/pam-demarre")).unwrap();
    let mut applying = root.start(false);
    applying.ready();
    applying.proofs();
    let plan = applying.plan();
    root.write("run/pam-silencieux", "fixture uniquement\n");
    applying.send(&format!("apply {plan}"));
    await_marker(&root.path.join("run/pam-demarre"));
    assert!(root.read("etc/pam.d/sudo").contains("pam_u2f.so"));
    applying.send("cancel");
    let result = applying.result(None).0;
    assert_eq!(result["status"], "error");
    assert!(
        result["text"]
            .as_str()
            .unwrap()
            .contains("configuration sudo restaurée")
    );
    assert_eq!(root.read("etc/pam.d/sudo"), SUDO);
    root.absent("etc/pam.d/sorry-dave-esc-test");
    applying.finish(true);
    fs::remove_file(root.path.join("run/pam-silencieux")).unwrap();

    let mut short = Command::new("build/supervision-tests/test_supervision_pam")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    let keep_open = short.stdin.take().unwrap();
    let started = Instant::now();
    let mut observed = std::collections::BTreeSet::new();
    let end = started + Duration::from_secs(5);
    while short.try_wait().unwrap().is_none() {
        observed.extend(descendants(short.id()));
        if Instant::now() >= end {
            short.kill().unwrap();
            short.wait().unwrap();
            panic!("superviseur de test dépasse sa borne externe");
        }
        thread::sleep(Duration::from_millis(10));
    }
    let output = short.wait_with_output().unwrap();
    assert!(started.elapsed() < Duration::from_secs(5));
    assert!(!observed.is_empty());
    for pid in observed {
        assert!(
            !Path::new(&format!("/proc/{pid}")).exists(),
            "worker de test non récolté"
        );
    }
    drop(keep_open);
    assert!(output.status.success());
    assert!(output.stderr.is_empty());
    assert!(
        String::from_utf8(output.stdout)
            .unwrap()
            .ends_with("TIMEOUT_REAPED\n")
    );
    println!("Annulation native silencieuse, EOF tous canaux, récolte et délai court vérifiés.");
    cancellation_enrollment(root);
}

fn cancellation_enrollment(root: &Rootfs) {
    let keys = root.read("etc/security/sorry-dave-esc/touch.keys");
    let head = root.read("var/lib/sorry-dave-esc/transactions/HEAD");
    root.write("run/fixture-mode", "silent\n");
    let mut session = root.start(false);
    session.ready();
    session.send("enroll touch");
    await_marker(&root.path.join("run/enroll-demarre"));
    let workers: Vec<_> = descendants(session.child.id())
        .into_iter()
        .filter(|pid| {
            fs::read(format!("/proc/{pid}/cmdline"))
                .unwrap_or_default()
                .split(|byte| *byte == 0)
                .any(|arg| arg == b"/usr/bin/pamu2fcfg")
        })
        .collect();
    assert_eq!(workers.len(), 1);
    session.send("cancel");
    assert_eq!(session.result(None).0["status"], "error");
    for pid in workers {
        assert!(!Path::new(&format!("/proc/{pid}")).exists());
    }
    session.command("status", None, "ok");
    session.finish(true);
    assert_eq!(root.read("etc/security/sorry-dave-esc/touch.keys"), keys);
    assert_eq!(root.read("var/lib/sorry-dave-esc/transactions/HEAD"), head);
    fs::remove_file(root.path.join("run/enroll-demarre")).unwrap();
    let mut raw = root.command(false).spawn().unwrap();
    let mut input = raw.stdin.take().unwrap();
    writeln!(input, "enroll touch").unwrap();
    input.flush().unwrap();
    await_marker(&root.path.join("run/enroll-demarre"));
    let children = descendants(raw.id());
    drop(raw.stdout.take());
    drop(raw.stderr.take());
    drop(input);
    let end = Instant::now() + Duration::from_secs(5);
    while raw.try_wait().unwrap().is_none() {
        assert!(Instant::now() < end, "enrôlement ne termine pas sur EOF");
        thread::sleep(Duration::from_millis(10));
    }
    for pid in children {
        assert!(!Path::new(&format!("/proc/{pid}")).exists());
    }
    assert_eq!(root.read("etc/security/sorry-dave-esc/touch.keys"), keys);
    assert_eq!(root.read("var/lib/sorry-dave-esc/transactions/HEAD"), head);
    root.write("run/fixture-mode", "normal\n");
    println!("Enrôlement simulé PTY : annulation et EOF avant toute écriture vérifiés.");
}
