//! `scanman-spell`, Scanman's spelling helper: a small program of its own (GPL-2.0-or-later,
//! because libvoikko and its Finnish dictionary are) that Scanman starts and talks to over
//! pipes. Each line on stdin is one JSON request; each answer is one JSON line on stdout.
//!
//! - `{"op":"hello"}` → `{"ok":{"protocol":1,"version":"0.1.0"}}`
//! - `{"op":"check","dictionary":"<folder>","words":["kissa","kisa"]}` →
//!   `{"ok":{"known":[true,false]}}`
//! - `{"op":"suggest","dictionary":"<folder>","word":"kisssa"}` →
//!   `{"ok":{"suggestions":["kissa"]}}`
//! - A request that can't be answered: `{"error":"…"}`.
//!
//! A dictionary is a folder: a Voikko dictionary (with its `5/` folder) is checked with
//! Voikko, one holding a Hunspell `.aff` and `.dic` with spellbook. Each is opened the first
//! time it's asked for and kept open.

mod engine;
mod hunspell;
mod protocol;
mod voikko;

use std::io::{BufRead, Write};

fn main() {
    let mut engines = engine::Engines::default();
    let stdin = std::io::stdin();
    let mut stdout = std::io::stdout().lock();
    for line in stdin.lock().lines() {
        let Ok(line) = line else { break };
        if line.trim().is_empty() {
            continue;
        }
        let answer = protocol::answer(&line, &mut engines);
        if writeln!(stdout, "{answer}").and_then(|_| stdout.flush()).is_err() {
            break;
        }
    }
}
