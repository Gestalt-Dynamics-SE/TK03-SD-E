//! Type stdin into the dedicated QEMU qualification VM; never host input.
#![forbid(unsafe_code)]
#![deny(warnings)]
use std::{
    io::{self, BufRead, BufReader, Read, Write},
    os::unix::net::UnixStream,
    thread,
    time::Duration,
};
fn reply(reader: &mut BufReader<UnixStream>) {
    loop {
        let mut line = String::new();
        assert!(reader.read_line(&mut line).unwrap() > 0);
        assert!(!line.contains("\"error\""), "QMP rejected input");
        if line.contains("\"return\"") {
            break;
        }
    }
}
fn main() {
    let mut text = String::new();
    io::stdin().read_to_string(&mut text).unwrap();
    assert!(text.len() <= 512);
    let mut stream = UnixStream::connect("/tmp/fido2-debian12-qmp.sock").unwrap();
    stream
        .set_read_timeout(Some(Duration::from_secs(5)))
        .unwrap();
    let mut reader = BufReader::new(stream.try_clone().unwrap());
    let mut greeting = String::new();
    reader.read_line(&mut greeting).unwrap();
    assert!(greeting.contains("QMP"));
    writeln!(stream, "{{\"execute\":\"qmp_capabilities\"}}").unwrap();
    reply(&mut reader);
    for ch in text.chars() {
        let key = match ch {
            'a'..='z' | '0'..='9' => ch.to_string(),
            'A'..='Z' => format!("shift-{}", ch.to_ascii_lowercase()),
            ' ' => "spc".into(),
            '\n' => "ret".into(),
            '-' => "minus".into(),
            '=' => "equal".into(),
            '/' => "slash".into(),
            '.' => "dot".into(),
            '_' => "shift-minus".into(),
            '!' => "shift-1".into(),
            ':' => "shift-semicolon".into(),
            _ => panic!("unsupported qualification key"),
        };
        writeln!(stream, "{{\"execute\":\"human-monitor-command\",\"arguments\":{{\"command-line\":\"sendkey {key} 10\"}}}}").unwrap();
        reply(&mut reader);
        thread::sleep(Duration::from_millis(30));
    }
    println!("QEMU virtual keyboard input delivered (contents omitted).");
}
