//! The helper as Scanman uses it: started as a program, requests on stdin, answers on stdout.

use std::io::{BufRead, BufReader, Write};
use std::process::{Command, Stdio};

use serde_json::{Value, json};

#[test]
fn answers_a_line_for_each_request() {
    let mut child =
        Command::new(env!("CARGO_BIN_EXE_scanman-spell")).stdin(Stdio::piped()).stdout(Stdio::piped()).spawn().unwrap();
    let mut input = child.stdin.take().unwrap();
    let mut output = BufReader::new(child.stdout.take().unwrap());
    let mut ask = |request: Value| -> Value {
        writeln!(input, "{request}").unwrap();
        let mut line = String::new();
        output.read_line(&mut line).unwrap();
        serde_json::from_str(&line).unwrap()
    };
    assert_eq!(ask(json!({ "op": "hello" }))["ok"]["protocol"], 1);
    let dir = tempfile::tempdir().unwrap();
    std::fs::write(dir.path().join("xx.aff"), "SET UTF-8\n").unwrap();
    std::fs::write(dir.path().join("xx.dic"), "1\nmetsä\n").unwrap();
    let checked = ask(json!({ "op": "check", "dictionary": dir.path(), "words": ["metsä", "metsa"] }));
    assert_eq!(checked["ok"]["known"], json!([true, false]));
    // Finnish with Voikko, where Homebrew's dictionary is.
    let voikko = std::path::Path::new("/opt/homebrew/lib/voikko");
    if voikko.join("5").is_dir() {
        let checked = ask(json!({ "op": "check", "dictionary": voikko, "words": ["linja-auto", "linjaauto"] }));
        assert_eq!(checked["ok"]["known"], json!([true, false]));
    }
    drop(input);
    assert!(child.wait().unwrap().success(), "it ends when its input does");
}
