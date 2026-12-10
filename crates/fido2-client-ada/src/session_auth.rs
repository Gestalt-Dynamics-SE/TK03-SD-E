//! Session interactive avec le helper installé. Aucun chemin ou utilisateur fourni
//! par la GUI. Le moteur reste seul responsable des autorisations et transactions.
use serde_json::Value;
use std::{
    io::{BufRead, BufReader, Read, Write},
    process::{Child, Command, Stdio},
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
        mpsc::{self, Receiver, SyncSender, TryRecvError},
    },
    thread,
    time::{Duration, Instant},
};

// A plan carries both PAM versions plus JSON escaping (up to six bytes per
// source byte). Keep the complete event bounded, including its envelope.
const MAX_LINE: usize = 1_048_576;
const SESSION_LIMIT: Duration = Duration::from_secs(15 * 60);
const CLEANUP_LIMIT: Duration = Duration::from_secs(2);

#[derive(Debug, PartialEq)]
pub enum Event {
    Ready(String),
    Info(String),
    Prompt {
        text: String,
        secret: bool,
    },
    Plan {
        text: String,
        plan: String,
    },
    Result {
        text: String,
        status: String,
    },
    State {
        text: String,
        key_tested: bool,
        password_tested: bool,
        applied: bool,
    },
    Closed(String),
}

#[derive(Clone, Copy)]
pub enum Profile {
    Touch,
    Pin,
}
impl Profile {
    fn wire(self) -> &'static str {
        match self {
            Self::Touch => "touch",
            Self::Pin => "pin",
        }
    }
}

pub enum Operation {
    Enroll(Profile),
    TestKey(Profile),
    TestPassword,
    Plan(Profile),
    Apply(String),
    Rollback,
    Status,
}
impl Operation {
    fn wire(&self) -> Result<String, String> {
        Ok(match self {
            Self::Enroll(p) => format!("enroll {}", p.wire()),
            Self::TestKey(p) => format!("test-key {}", p.wire()),
            Self::TestPassword => "test-password".into(),
            Self::Plan(p) => format!("plan {}", p.wire()),
            Self::Apply(hash) if valid_plan(hash) => format!("apply {hash}"),
            Self::Apply(_) => return Err("Empreinte de plan invalide.".into()),
            Self::Rollback => "rollback".into(),
            Self::Status => "status".into(),
        })
    }
}

fn valid_plan(s: &str) -> bool {
    s.len() == 64 && s.bytes().all(|b| b.is_ascii_hexdigit())
}

struct Secret(Vec<u8>);
impl Drop for Secret {
    fn drop(&mut self) {
        self.0.fill(0);
    }
}
enum Request {
    Operation(Operation),
    Response(Secret),
    Cancel,
}

pub struct Session {
    tx: Option<SyncSender<Request>>,
    events: Receiver<Event>,
    closing: Arc<AtomicBool>,
}
impl Drop for Session {
    fn drop(&mut self) {
        self.close();
    }
}
impl Session {
    pub fn open() -> Self {
        let (tx, rx) = mpsc::sync_channel(4);
        let (events_tx, events) = mpsc::sync_channel(32);
        let closing = Arc::new(AtomicBool::new(false));
        let worker_closing = Arc::clone(&closing);
        thread::spawn(move || {
            let process = Command::new("/usr/bin/pkexec")
                .args([
                    "--disable-internal-agent",
                    "/usr/libexec/gestalt-fido2/gd_fido2_auth",
                    "--session",
                ])
                .stdin(Stdio::piped())
                .stdout(Stdio::piped())
                .stderr(Stdio::piped())
                .spawn();
            match process {
                Ok(child) => run(child, rx, &events_tx, &worker_closing),
                Err(_) => {
                    let _ = events_tx.try_send(Event::Closed(
                        "Helper installé indisponible ; session non ouverte.".into(),
                    ));
                }
            }
        });
        Self {
            tx: Some(tx),
            events,
            closing,
        }
    }
    pub fn close(&mut self) {
        self.closing.store(true, Ordering::Release);
        self.tx = None;
    }
    pub fn operation(&self, op: Operation) -> Result<(), String> {
        op.wire()?;
        self.tx
            .as_ref()
            .ok_or("Session fermée.")?
            .try_send(Request::Operation(op))
            .map_err(|_| "Session indisponible ou occupée.".into())
    }
    pub fn response(&self, text: String) -> Result<(), String> {
        let bytes = Secret(text.into_bytes());
        if bytes.0.len() > 1024 || bytes.0.iter().any(|b| matches!(b, 0 | b'\r' | b'\n')) {
            return Err("Réponse refusée : longueur ou caractères interdits.".into());
        }
        self.tx
            .as_ref()
            .ok_or("Session fermée.")?
            .try_send(Request::Response(bytes))
            .map_err(|_| "Session indisponible.".into())
    }
    pub fn cancel(&self) -> Result<(), String> {
        self.tx
            .as_ref()
            .ok_or("Session fermée.")?
            .try_send(Request::Cancel)
            .map_err(|_| "Session indisponible.".into())
    }
    pub fn poll(&self) -> Result<Event, TryRecvError> {
        self.events.try_recv()
    }
}

pub fn parse_event(line: &[u8]) -> Result<Event, String> {
    let invalid = || "Réponse du helper incompatible ; session interrompue.".to_owned();
    if line.len() > MAX_LINE {
        return Err(invalid());
    }
    let value: Value = serde_json::from_slice(line).map_err(|_| invalid())?;
    let obj = value.as_object().ok_or_else(invalid)?;
    let kind = obj
        .get("event")
        .and_then(Value::as_str)
        .ok_or_else(invalid)?;
    let text = obj
        .get("text")
        .and_then(Value::as_str)
        .ok_or_else(invalid)?
        .to_owned();
    let fields: &[&str] = match kind {
        "ready" | "info" => &["event", "text"],
        "prompt" => &["event", "text", "secret"],
        "plan" => &["event", "text", "plan"],
        "result" => &["event", "text", "status"],
        "state" => &["event", "text", "key_tested", "password_tested", "applied"],
        _ => return Err(invalid()),
    };
    if obj.len() != fields.len() || obj.keys().any(|k| !fields.contains(&k.as_str())) {
        return Err(invalid());
    }
    let string = |key: &str| obj.get(key).and_then(Value::as_str).ok_or_else(invalid);
    let boolean = |key: &str| obj.get(key).and_then(Value::as_bool).ok_or_else(invalid);
    Ok(match kind {
        "ready" => Event::Ready(text),
        "info" => Event::Info(text),
        "prompt" => {
            if text.trim().is_empty() {
                return Err(invalid());
            }
            Event::Prompt {
                text,
                secret: boolean("secret")?,
            }
        }
        "plan" => {
            let plan = string("plan")?;
            if !valid_plan(plan) || text.trim().is_empty() {
                return Err(invalid());
            }
            Event::Plan {
                text,
                plan: plan.into(),
            }
        }
        "result" => {
            let status = string("status")?;
            if !["ok", "error", "partial"].contains(&status) {
                return Err(invalid());
            }
            Event::Result {
                text,
                status: status.into(),
            }
        }
        "state" => Event::State {
            text,
            key_tested: boolean("key_tested")?,
            password_tested: boolean("password_tested")?,
            applied: boolean("applied")?,
        },
        _ => return Err(invalid()),
    })
}

fn read_line_bounded(reader: &mut impl BufRead) -> Result<Option<Vec<u8>>, ()> {
    let mut line = Vec::new();
    loop {
        let available = reader.fill_buf().map_err(|_| ())?;
        if available.is_empty() {
            return if line.is_empty() { Ok(None) } else { Err(()) };
        }
        let count = available
            .iter()
            .position(|b| *b == b'\n')
            .map_or(available.len(), |n| n + 1);
        if line.len() + count > MAX_LINE + 1 {
            return Err(());
        }
        let complete = available[count - 1] == b'\n';
        line.extend_from_slice(&available[..count]);
        reader.consume(count);
        if complete {
            line.pop();
            return Ok(Some(line));
        }
    }
}

#[derive(PartialEq)]
enum Phase {
    Starting,
    Idle,
    Busy,
    Prompt,
    Cancelling,
}
struct Protocol {
    phase: Phase,
    plan: Option<String>,
}
#[derive(Debug, PartialEq)]
enum RequestEffect {
    Write,
    Ignore,
}
impl Protocol {
    fn new() -> Self {
        Self {
            phase: Phase::Starting,
            plan: None,
        }
    }
    fn event(&mut self, event: &Event) -> Result<(), String> {
        match event {
            Event::Ready(_) if self.phase == Phase::Starting => self.phase = Phase::Idle,
            Event::Result { text, status }
                if self.phase == Phase::Starting && status == "error" =>
            {
                // A startup refusal is terminal, never an operational session.
                return Err(text.clone());
            }
            Event::Prompt { .. } if self.phase == Phase::Busy => self.phase = Phase::Prompt,
            // These may already be in flight when cancellation is requested.
            Event::Prompt { .. } | Event::Plan { .. } if self.phase == Phase::Cancelling => (),
            Event::Plan { plan, .. } if self.phase == Phase::Busy => self.plan = Some(plan.clone()),
            Event::Result { status, .. }
                if matches!(self.phase, Phase::Busy | Phase::Prompt | Phase::Cancelling) =>
            {
                self.phase = Phase::Idle;
                if status != "ok" {
                    self.plan = None;
                }
            }
            Event::Info(_) | Event::State { .. } => (),
            _ => return Err("Protocole du helper invalide ; session interrompue.".into()),
        }
        Ok(())
    }
    fn request(&mut self, request: &Request) -> Result<RequestEffect, ()> {
        match request {
            Request::Operation(op) if self.phase == Phase::Idle => {
                if let Operation::Apply(hash) = op
                    && self.plan.as_ref() != Some(hash)
                {
                    return Err(());
                }
                self.plan = None;
                self.phase = Phase::Busy;
            }
            Request::Response(_) if self.phase == Phase::Prompt => self.phase = Phase::Busy,
            Request::Cancel if matches!(self.phase, Phase::Busy | Phase::Prompt) => {
                self.plan = None;
                self.phase = Phase::Cancelling
            }
            // The terminal result can beat a GUI cancellation already queued.
            // Do not turn that stale cancellation into an idle engine command.
            Request::Cancel if self.phase == Phase::Idle => return Ok(RequestEffect::Ignore),
            _ => return Err(()),
        }
        Ok(RequestEffect::Write)
    }
}

fn run(
    mut child: Child,
    requests: Receiver<Request>,
    events: &SyncSender<Event>,
    closing: &AtomicBool,
) {
    let (Some(mut input), Some(output), Some(error)) =
        (child.stdin.take(), child.stdout.take(), child.stderr.take())
    else {
        let _ = child.kill();
        let _ = child.wait();
        let _ = events.try_send(Event::Closed("Canaux du helper indisponibles.".into()));
        return;
    };
    let (out_tx, out_rx) = mpsc::sync_channel(32);
    thread::spawn(move || {
        let mut reader = BufReader::new(output);
        loop {
            match read_line_bounded(&mut reader) {
                Ok(Some(line)) => {
                    // Bounded backpressure: retain valid lines until consumed.
                    // Dropping out_rx on shutdown also releases a blocked send.
                    if out_tx.send(Ok(line)).is_err() {
                        return;
                    }
                }
                Ok(None) => return,
                Err(()) => {
                    let _ = out_tx.send(Err(()));
                    return;
                }
            }
        }
    });
    let (err_tx, err_rx) = mpsc::sync_channel(1);
    thread::spawn(move || {
        let mut bounded = error.take((MAX_LINE + 1) as u64);
        let mut buffer = [0_u8; 1024];
        if !matches!(bounded.read(&mut buffer), Ok(0)) {
            let _ = err_tx.try_send(());
        }
        buffer.fill(0);
    });
    let start = Instant::now();
    let mut protocol = Protocol::new();
    let mut exited_at: Option<Instant> = None;
    let reason = loop {
        if closing.load(Ordering::Acquire) {
            break "Fermeture demandée ; état système à vérifier.".into();
        }
        if start.elapsed() >= SESSION_LIMIT {
            break "Session expirée. État du système à vérifier.".into();
        }
        if err_rx.try_recv().is_ok() {
            break "Le helper a signalé une erreur. Aucun succès déduit.".into();
        }
        match requests.try_recv() {
            Ok(request) => {
                let effect = match protocol.request(&request) {
                    Ok(effect) => effect,
                    Err(()) => break "Commande incompatible avec l’état de session.".into(),
                };
                let result = match (&request, effect) {
                    (_, RequestEffect::Ignore) => Ok(()),
                    (Request::Operation(op), RequestEffect::Write) => op
                        .wire()
                        .map_err(|_| ())
                        .and_then(|line| writeln!(input, "{line}").map_err(|_| ())),
                    (Request::Response(secret), RequestEffect::Write) => input
                        .write_all(b"response:")
                        .and_then(|()| input.write_all(&secret.0))
                        .and_then(|()| input.write_all(b"\n"))
                        .map_err(|_| ()),
                    (Request::Cancel, RequestEffect::Write) => {
                        input.write_all(b"cancel\n").map_err(|_| ())
                    }
                };
                if result.is_err() || input.flush().is_err() {
                    break "Écriture vers le helper interrompue.".into();
                }
            }
            Err(TryRecvError::Disconnected) => {
                break "Session fermée ; état à vérifier avant toute nouvelle action.".into();
            }
            Err(TryRecvError::Empty) => (),
        }
        match out_rx.try_recv() {
            Ok(Ok(line)) => match parse_event(&line) {
                Ok(event) => {
                    if let Err(reason) = protocol.event(&event) {
                        break reason;
                    }
                    if events.try_send(event).is_err() {
                        break "Réponses du helper trop nombreuses.".into();
                    }
                }
                Err(_) => break "Protocole du helper invalide ; session interrompue.".into(),
            },
            Ok(Err(())) => break "Réponse du helper invalide ou trop volumineuse.".into(),
            Err(TryRecvError::Disconnected) => {
                break "Session du helper terminée ; état à vérifier.".into();
            }
            Err(TryRecvError::Empty) => (),
        }
        match child.try_wait() {
            Ok(Some(_)) => {
                // Drain queued output, but an inherited writer must not keep
                // a dead helper's session alive for the full session lifetime.
                let exited = exited_at.get_or_insert_with(Instant::now);
                if exited.elapsed() >= CLEANUP_LIMIT {
                    break "Session du helper terminée ; état à vérifier.".into();
                }
            }
            Ok(None) => (),
            Err(_) => break "État du processus helper inaccessible.".into(),
        }
        thread::sleep(Duration::from_millis(20));
    };
    drop(input); // EOF is the helper's cancellation contract, even when privileged.
    let deadline = Instant::now() + CLEANUP_LIMIT;
    loop {
        match child.try_wait() {
            Ok(Some(_)) => break,
            _ if Instant::now() >= deadline => {
                if child.kill().is_ok() {
                    let _ = child.wait();
                }
                break;
            }
            _ => thread::sleep(Duration::from_millis(20)),
        }
    }
    let _ = events.try_send(Event::Closed(reason));
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn bounded_lines_reject_truncation_and_overflow() {
        assert_eq!(
            read_line_bounded(&mut &b"ok\n"[..]),
            Ok(Some(b"ok".to_vec()))
        );
        assert!(read_line_bounded(&mut &b"truncated"[..]).is_err());
        let huge = vec![b'x'; MAX_LINE + 2];
        assert!(read_line_bounded(&mut huge.as_slice()).is_err());
    }
    #[test]
    fn large_plan_events_fit_the_bounded_json_contract() {
        let json = serde_json::json!({"event": "plan", "text": "x".repeat(800 * 1024), "plan": "a".repeat(64)});
        let mut line = serde_json::to_vec(&json).unwrap();
        assert!(line.len() > 800 * 1024 && line.len() < MAX_LINE);
        assert!(
            matches!(parse_event(&line), Ok(Event::Plan { text, .. }) if text.len() == 800 * 1024)
        );
        line.push(b'\n');
        assert!(read_line_bounded(&mut line.as_slice()).unwrap().is_some());
        let excessive = serde_json::to_vec(&serde_json::json!({"event": "plan", "text": "x".repeat(MAX_LINE), "plan": "a".repeat(64)})).unwrap();
        assert!(parse_event(&excessive).is_err());
        assert!(read_line_bounded(&mut excessive.as_slice()).is_err());
    }
    #[test]
    fn protocol_rejects_unknown_and_wrong_types() {
        for bytes in [
            br#"{"event":"unknown","text":"x"}"#.as_slice(),
            br#"{"event":"prompt","text":"x","secret":"true"}"#,
            br#"{"event":"result","text":"x","status":"success"}"#,
            br#"{"event":"ready","text":"x","extra":1}"#,
        ] {
            assert!(parse_event(bytes).is_err());
        }
    }
    #[test]
    fn operation_order_and_plan_binding_are_enforced() {
        let mut p = Protocol::new();
        assert!(p.request(&Request::Operation(Operation::Status)).is_err());
        p.event(&Event::Ready(String::new())).unwrap();
        p.request(&Request::Operation(Operation::Plan(Profile::Touch)))
            .unwrap();
        assert!(p.request(&Request::Operation(Operation::Rollback)).is_err());
        let hash = "a".repeat(64);
        p.event(&Event::Plan {
            text: String::new(),
            plan: hash.clone(),
        })
        .unwrap();
        p.event(&Event::Result {
            text: String::new(),
            status: "ok".into(),
        })
        .unwrap();
        assert!(
            p.request(&Request::Operation(Operation::Apply("b".repeat(64))))
                .is_err()
        );
        p.request(&Request::Operation(Operation::Apply(hash)))
            .unwrap();
        p.event(&Event::Prompt {
            text: String::new(),
            secret: true,
        })
        .unwrap();
        p.request(&Request::Response(Secret(b"fixture".to_vec())))
            .unwrap();
    }
    #[test]
    fn closed_vocabulary_cannot_inject_lines() {
        assert!(Operation::Apply("a\nrollback".into()).wire().is_err());
        assert_eq!(
            Operation::Enroll(Profile::Pin).wire().unwrap(),
            "enroll pin"
        );
    }
    #[test]
    fn secret_response_is_bounded_and_never_becomes_a_command() {
        let (tx, rx) = mpsc::sync_channel(4);
        let (_etx, events) = mpsc::sync_channel(4);
        let session = Session {
            tx: Some(tx),
            events,
            closing: Arc::new(AtomicBool::new(false)),
        };
        for invalid in [
            "x\nrollback".into(),
            "x\r".into(),
            "x\0".into(),
            "x".repeat(1025),
        ] {
            assert!(session.response(invalid).is_err());
            assert!(matches!(rx.try_recv(), Err(TryRecvError::Empty)));
        }
        session.response("fictif".into()).unwrap();
        assert!(matches!(rx.try_recv(), Ok(Request::Response(secret)) if secret.0 == b"fictif"));
    }

    #[test]
    fn cancellation_is_single_and_preserves_result_handshake() {
        for with_prompt in [false, true] {
            let mut p = Protocol::new();
            p.event(&Event::Ready(String::new())).unwrap();
            p.request(&Request::Operation(Operation::TestPassword))
                .unwrap();
            if with_prompt {
                p.event(&Event::Prompt {
                    text: "fixture".into(),
                    secret: true,
                })
                .unwrap();
            }
            assert_eq!(p.request(&Request::Cancel), Ok(RequestEffect::Write));
            assert!(p.request(&Request::Cancel).is_err());
            assert!(
                p.request(&Request::Response(Secret(b"fictif".to_vec())))
                    .is_err()
            );
            p.event(&Event::Prompt {
                text: "prompt deja emis".into(),
                secret: true,
            })
            .unwrap();
            p.event(&Event::Plan {
                text: "plan deja emis".into(),
                plan: "a".repeat(64),
            })
            .unwrap();
            assert!(p.phase == Phase::Cancelling && p.plan.is_none());
            p.event(&Event::State {
                text: "restauration terminee".into(),
                key_tested: false,
                password_tested: false,
                applied: false,
            })
            .unwrap();
            assert!(p.phase == Phase::Cancelling);
            p.event(&Event::Result {
                text: "annulé".into(),
                status: "error".into(),
            })
            .unwrap();
            assert_eq!(p.request(&Request::Cancel), Ok(RequestEffect::Ignore));
            p.request(&Request::Operation(Operation::Status)).unwrap();
        }
    }
    fn fixture_process(code: &str) -> (Child, std::path::PathBuf) {
        let stamp = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!(
            "fido2-session-fixture-{}-{stamp}",
            std::process::id()
        ));
        std::fs::create_dir(&dir).unwrap();
        let source = dir.join("fixture.rs");
        let binary = dir.join("fixture");
        std::fs::write(&source, code).unwrap();
        assert!(
            Command::new("rustc")
                .args(["--edition=2024", "-Dwarnings"])
                .arg(&source)
                .arg("-o")
                .arg(&binary)
                .status()
                .unwrap()
                .success()
        );
        let child = Command::new(&binary)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .unwrap();
        (child, dir)
    }
    #[test]
    fn startup_refusal_preserves_reason_without_authorizing_operations() {
        let mut p = Protocol::new();
        assert_eq!(
            p.event(&Event::Result {
                text: "Stockage protégé refusé.".into(),
                status: "error".into(),
            }),
            Err("Stockage protégé refusé.".into())
        );
        assert!(p.phase == Phase::Starting);
        assert!(p.request(&Request::Operation(Operation::Status)).is_err());
        for status in ["ok", "partial"] {
            assert!(
                p.event(&Event::Result {
                    text: "inattendu".into(),
                    status: status.into()
                })
                .is_err()
            );
            assert!(p.phase == Phase::Starting);
        }
    }
    #[test]
    fn pipe_fixture_delivers_startup_refusal_only_as_closed() {
        let (child, dir) = fixture_process(
            r##"
fn main() {
    println!("{}", r#"{"event":"result","text":"Stockage protégé refusé.","status":"error"}"#);
    std::process::exit(1);
}
"##,
        );
        let (_tx, rx) = mpsc::sync_channel(4);
        let (etx, erx) = mpsc::sync_channel(32);
        let worker = thread::spawn(move || run(child, rx, &etx, &AtomicBool::new(false)));
        assert_eq!(
            erx.recv_timeout(Duration::from_secs(4)).unwrap(),
            Event::Closed("Stockage protégé refusé.".into())
        );
        worker.join().unwrap();
        assert!(matches!(erx.try_recv(), Err(TryRecvError::Disconnected)));
        std::fs::remove_dir_all(dir).unwrap();
    }
    #[test]
    fn pipe_fixture_exercises_prompt_response_result_and_eof() {
        let (child, dir) = fixture_process(
            r##"
use std::io::{self, BufRead, Write};
fn send(text: &str) { println!("{text}"); io::stdout().flush().unwrap(); }
fn main() {
    send(r#"{"event":"ready","text":"fixture"}"#);
    for line in io::stdin().lock().lines() {
        match line.unwrap().as_str() {
            "test-password" => {
                for i in 0..64 {
                    send(&format!(r#"{{"event":"info","text":"message {i}"}}"#));
                }
                send(r#"{"event":"prompt","text":"Secret fictif","secret":true}"#);
            }
            "response:fixture-secret" => {
                send(r#"{"event":"state","text":"fixture","key_tested":false,"password_tested":true,"applied":false}"#);
                send(r#"{"event":"result","text":"preuve fictive","status":"ok"}"#);
            }
            _ => std::process::exit(2),
        }
    }
}
"##,
        );
        let (tx, rx) = mpsc::sync_channel(4);
        let (etx, erx) = mpsc::sync_channel(32);
        let worker = thread::spawn(move || run(child, rx, &etx, &AtomicBool::new(false)));
        let next = || erx.recv_timeout(Duration::from_secs(4)).unwrap();
        assert!(matches!(next(), Event::Ready(_)));
        tx.send(Request::Operation(Operation::TestPassword))
            .unwrap();
        for i in 0..64 {
            assert_eq!(next(), Event::Info(format!("message {i}")));
        }
        assert!(matches!(next(), Event::Prompt { secret: true, .. }));
        tx.send(Request::Response(Secret(b"fixture-secret".to_vec())))
            .unwrap();
        assert!(matches!(
            next(),
            Event::State {
                password_tested: true,
                applied: false,
                ..
            }
        ));
        assert!(matches!(next(), Event::Result { status, .. } if status == "ok"));
        drop(tx);
        assert!(matches!(next(), Event::Closed(_)));
        worker.join().unwrap();
        std::fs::remove_dir_all(dir).unwrap();
    }
    #[test]
    fn busy_cancel_handles_late_prompt_and_late_cancel_without_closing() {
        let (child, dir) = fixture_process(
            r##"
use std::io::{self, BufRead, Write};
fn send(text: &str) { println!("{text}"); io::stdout().flush().unwrap(); }
fn main() {
    send(r#"{"event":"ready","text":"fixture"}"#);
    let mut lines = io::stdin().lock().lines();
    assert_eq!(lines.next().unwrap().unwrap(), "test-password");
    send(r#"{"event":"info","text":"working"}"#);
    assert_eq!(lines.next().unwrap().unwrap(), "cancel");
    send(r#"{"event":"prompt","text":"already in flight","secret":true}"#);
    send(r#"{"event":"state","text":"cleaned","key_tested":false,"password_tested":false,"applied":false}"#);
    send(r#"{"event":"result","text":"cancelled","status":"error"}"#);
    // A cancellation queued after the result must never reach this input.
    assert_eq!(lines.next().unwrap().unwrap(), "status");
    send(r#"{"event":"result","text":"session still usable","status":"ok"}"#);
    assert!(lines.next().is_none());
}
"##,
        );
        let (tx, rx) = mpsc::sync_channel(4);
        let (etx, erx) = mpsc::sync_channel(32);
        let worker = thread::spawn(move || run(child, rx, &etx, &AtomicBool::new(false)));
        let next = || erx.recv_timeout(Duration::from_secs(4)).unwrap();
        assert!(matches!(next(), Event::Ready(_)));
        tx.send(Request::Operation(Operation::TestPassword))
            .unwrap();
        assert_eq!(next(), Event::Info("working".into()));
        tx.send(Request::Cancel).unwrap();
        assert!(matches!(next(), Event::Prompt { .. }));
        assert!(matches!(next(), Event::State { .. }));
        assert!(matches!(next(), Event::Result { status, .. } if status == "error"));
        tx.send(Request::Cancel).unwrap();
        tx.send(Request::Operation(Operation::Status)).unwrap();
        assert!(
            matches!(next(), Event::Result { text, status } if status == "ok" && text == "session still usable")
        );
        drop(tx);
        assert!(matches!(next(), Event::Closed(_)));
        worker.join().unwrap();
        std::fs::remove_dir_all(dir).unwrap();
    }
    #[test]
    fn exited_process_does_not_wait_for_descendants_stdout() {
        let (child, dir) = fixture_process(
            r##"
use std::{io::{self, BufRead, Write}, process::{Command, Stdio}, time::{Duration, Instant}};
fn send(text: &str) { println!("{text}"); io::stdout().flush().unwrap(); }
fn main() {
    if std::env::args().nth(1).as_deref() == Some("hold") {
        let stop = std::env::current_exe().unwrap().with_file_name("stop");
        let deadline = Instant::now() + Duration::from_secs(10);
        while !stop.exists() && Instant::now() < deadline {
            std::thread::sleep(Duration::from_millis(10));
        }
        return;
    }
    send(r#"{"event":"ready","text":"fixture"}"#);
    let mut command = String::new();
    io::stdin().lock().read_line(&mut command).unwrap();
    assert_eq!(command, "status\n");
    let holder = Command::new(std::env::current_exe().unwrap()).arg("hold")
        .stdin(Stdio::null()).stdout(Stdio::inherit()).stderr(Stdio::null()).spawn().unwrap();
    send(&format!(r#"{{"event":"info","text":"{}"}}"#, holder.id()));
    send(r#"{"event":"result","text":"terminé","status":"ok"}"#);
}
"##,
        );
        let (tx, rx) = mpsc::sync_channel(4);
        let (etx, erx) = mpsc::sync_channel(32);
        let worker = thread::spawn(move || run(child, rx, &etx, &AtomicBool::new(false)));
        let next = || erx.recv_timeout(Duration::from_secs(4)).unwrap();
        assert!(matches!(next(), Event::Ready(_)));
        let start = Instant::now();
        tx.send(Request::Operation(Operation::Status)).unwrap();
        let Event::Info(pid) = next() else {
            panic!("descendant PID absent");
        };
        let pid: u32 = pid.parse().unwrap();
        assert!(matches!(next(), Event::Result { status, .. } if status == "ok"));
        assert!(matches!(next(), Event::Closed(_)));
        worker.join().unwrap();
        let elapsed = start.elapsed();
        let process_path = std::path::PathBuf::from(format!("/proc/{pid}"));
        let holder_survived_closure = process_path.exists();
        // Stop the owned fixture cooperatively, with no external kill program.
        // Its independent ten-second deadline also bounds failure cleanup.
        std::fs::write(dir.join("stop"), b"stop\n").unwrap();
        let cleanup_deadline = Instant::now() + CLEANUP_LIMIT;
        while process_path.exists() && Instant::now() < cleanup_deadline {
            thread::sleep(Duration::from_millis(10));
        }
        assert!(elapsed < Duration::from_secs(4), "closure took {elapsed:?}");
        assert!(
            holder_survived_closure,
            "fixture did not retain stdout after closure"
        );
        assert!(!process_path.exists(), "fixture descendant was not reaped");
        assert!(matches!(erx.try_recv(), Err(TryRecvError::Disconnected)));
        std::fs::remove_dir_all(dir).unwrap();
    }
}
