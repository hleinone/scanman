//! The `scanman-spell` helper program, started when spelling is first needed and kept
//! running. One request at a time: a JSON line out, a JSON line back.

use std::io::{BufRead, BufReader, Write};
use std::path::PathBuf;
use std::process::{Child, ChildStdin, ChildStdout, Command, Stdio};
use std::sync::Mutex;

use serde_json::{Value, json};

use crate::{SpellError, Spelling};

/// The helper's file name.
#[cfg(not(windows))]
pub const SPELL_PROGRAM: &str = "scanman-spell";
#[cfg(windows)]
pub const SPELL_PROGRAM: &str = "scanman-spell.exe";

/// The protocol version this client speaks.
const PROTOCOL: u64 = 1;

struct Running {
    child: Child,
    input: ChildStdin,
    output: BufReader<ChildStdout>,
}

/// Why a request got no answer.
enum Failed {
    /// The helper answered with an error: it's still fine.
    Answered(SpellError),
    /// The pipes broke or the answer made no sense: the helper is started again.
    Broken(SpellError),
}

impl Running {
    fn ask(&mut self, request: &Value) -> Result<Value, Failed> {
        let broken = |e: &dyn std::fmt::Display| Failed::Broken(SpellError::Helper(e.to_string()));
        writeln!(self.input, "{request}").and_then(|_| self.input.flush()).map_err(|e| broken(&e))?;
        let mut line = String::new();
        if self.output.read_line(&mut line).map_err(|e| broken(&e))? == 0 {
            return Err(broken(&"it stopped"));
        }
        let answer: Value = serde_json::from_str(&line).map_err(|e| broken(&e))?;
        match (answer.get("ok"), answer.get("error")) {
            (Some(ok), _) => Ok(ok.clone()),
            (_, Some(error)) => {
                Err(Failed::Answered(SpellError::Helper(error.as_str().unwrap_or_default().to_owned())))
            }
            _ => Err(broken(&format!("unexpected answer {answer}"))),
        }
    }
}

impl Drop for Running {
    fn drop(&mut self) {
        _ = self.child.kill();
        _ = self.child.wait();
    }
}

/// Spelling by the helper program, with each language's dictionary in a folder of its own
/// (`<dictionaries>/<language>`).
pub struct HelperSpelling {
    program: PathBuf,
    dictionaries: PathBuf,
    running: Mutex<Option<Running>>,
}

impl HelperSpelling {
    pub fn new(program: PathBuf, dictionaries: PathBuf) -> Self {
        Self { program, dictionaries, running: Mutex::new(None) }
    }

    fn start(&self) -> Result<Running, SpellError> {
        if !self.program.is_file() {
            return Err(SpellError::NoHelper);
        }
        let mut command = Command::new(&self.program);
        command.stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::null());
        #[cfg(windows)]
        {
            // A console program started by a window program gets a console window of its
            // own, unless it's told not to.
            use std::os::windows::process::CommandExt;
            const CREATE_NO_WINDOW: u32 = 0x0800_0000;
            command.creation_flags(CREATE_NO_WINDOW);
        }
        let mut child = command.spawn().map_err(|e| SpellError::Helper(e.to_string()))?;
        let input = child.stdin.take().expect("piped");
        let output = BufReader::new(child.stdout.take().expect("piped"));
        let mut running = Running { child, input, output };
        let hello = running.ask(&json!({ "op": "hello" })).map_err(|(Failed::Answered(e) | Failed::Broken(e))| e)?;
        if hello["protocol"].as_u64() != Some(PROTOCOL) {
            return Err(SpellError::Helper(format!("it speaks protocol {}, not {PROTOCOL}", hello["protocol"])));
        }
        Ok(running)
    }

    /// Asks the helper, starting it (again, once, if it stopped) when needed.
    fn ask(&self, request: Value) -> Result<Value, SpellError> {
        let mut running = self.running.lock().unwrap_or_else(|e| e.into_inner());
        for attempt in 0..2 {
            if running.is_none() {
                *running = Some(self.start()?);
            }
            match running.as_mut().expect("started above").ask(&request) {
                Ok(answer) => return Ok(answer),
                Err(Failed::Answered(e)) => return Err(e),
                Err(Failed::Broken(e)) => {
                    *running = None;
                    if attempt == 1 {
                        return Err(e);
                    }
                }
            }
        }
        unreachable!("the second attempt returns")
    }

    fn dictionary(&self, language: &str) -> Result<PathBuf, SpellError> {
        let folder = self.dictionaries.join(language);
        if language.is_empty() || language.contains(['/', '\\', '.']) || !folder.is_dir() {
            return Err(SpellError::NoDictionary(language.to_owned()));
        }
        Ok(folder)
    }
}

impl Spelling for HelperSpelling {
    fn has(&self, language: &str) -> bool {
        self.program.is_file() && self.dictionary(language).is_ok()
    }

    fn check(&self, language: &str, words: &[String]) -> Result<Vec<bool>, SpellError> {
        if words.is_empty() {
            return Ok(Vec::new());
        }
        let dictionary = self.dictionary(language)?;
        let answer = self.ask(json!({ "op": "check", "dictionary": dictionary, "words": words }))?;
        let known: Vec<bool> =
            serde_json::from_value(answer["known"].clone()).map_err(|e| SpellError::Helper(e.to_string()))?;
        if known.len() != words.len() {
            return Err(SpellError::Helper("a wrong number of answers".into()));
        }
        Ok(known)
    }

    fn suggest(&self, language: &str, word: &str) -> Result<Vec<String>, SpellError> {
        let dictionary = self.dictionary(language)?;
        let answer = self.ask(json!({ "op": "suggest", "dictionary": dictionary, "word": word }))?;
        serde_json::from_value(answer["suggestions"].clone()).map_err(|e| SpellError::Helper(e.to_string()))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The helper in the workspace's target folder (`cargo test --workspace` builds it, for
    /// scanman-spell's own tests).
    fn built_helper() -> Option<PathBuf> {
        let profile = if cfg!(debug_assertions) { "debug" } else { "release" };
        let program = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../target").join(profile).join(SPELL_PROGRAM);
        if !program.is_file() {
            eprintln!("{} isn't built: skipped", program.display());
        }
        program.is_file().then_some(program)
    }

    #[test]
    fn without_the_helper_or_a_dictionary_there_is_no_spelling() {
        let dir = tempfile::tempdir().unwrap();
        let spelling = HelperSpelling::new(dir.path().join("nothing"), dir.path().to_owned());
        assert!(!spelling.has("fi"));
        assert_eq!(spelling.check("fi", &["kissa".into()]), Err(SpellError::NoDictionary("fi".into())));
        std::fs::create_dir(dir.path().join("fi")).unwrap();
        assert_eq!(spelling.check("fi", &["kissa".into()]), Err(SpellError::NoHelper));
        assert_eq!(spelling.check("../fi", &["kissa".into()]), Err(SpellError::NoDictionary("../fi".into())));
    }

    #[test]
    fn talks_to_the_helper_and_starts_it_again_if_it_stops() {
        let Some(program) = built_helper() else { return };
        let dir = tempfile::tempdir().unwrap();
        let fi = dir.path().join("xx");
        std::fs::create_dir(&fi).unwrap();
        std::fs::write(fi.join("xx.aff"), "SET UTF-8\nTRY aeioutlskn\n").unwrap();
        std::fs::write(fi.join("xx.dic"), "2\ntalo\nkissa\n").unwrap();
        let spelling = HelperSpelling::new(program, dir.path().to_owned());
        assert!(spelling.has("xx"));
        assert_eq!(spelling.check("xx", &["talo".into(), "tallo".into()]).unwrap(), [true, false]);
        assert!(spelling.suggest("xx", "kisa").unwrap().contains(&"kissa".to_owned()));
        // Stopped from outside: started again for the next request.
        spelling.running.lock().unwrap().as_mut().unwrap().child.kill().unwrap();
        assert_eq!(spelling.check("xx", &["kissa".into()]).unwrap(), [true]);
        // A broken dictionary is the helper's answer, not a reason to restart it.
        std::fs::create_dir(dir.path().join("yy")).unwrap();
        assert!(matches!(spelling.check("yy", &["a".into()]), Err(SpellError::Helper(m)) if m.contains("no .aff")));
    }

    /// Finnish with Voikko, from a folder whose name isn't in Windows' "ANSI" code page:
    /// `SCANMAN_TEST_VOIKKO_FI` names an unpacked voikko-fi (the folder holding `5/`). The
    /// Windows workflow sets it.
    #[test]
    fn checks_finnish_from_a_folder_with_any_letters() {
        let Some(program) = built_helper() else { return };
        let Some(voikko) = std::env::var_os("SCANMAN_TEST_VOIKKO_FI") else {
            eprintln!("SCANMAN_TEST_VOIKKO_FI isn't set: skipped");
            return;
        };
        let dir = tempfile::tempdir().unwrap();
        let dictionaries = dir.path().join("Jääskeläinen Ŝ 東京");
        copy_folder(voikko.as_ref(), &dictionaries.join("fi"));
        let spelling = HelperSpelling::new(program, dictionaries);
        assert!(spelling.has("fi"));
        let words = ["linja-auto", "linjaauto", "Hämeenlinnassa", "kisssa"].map(String::from);
        assert_eq!(spelling.check("fi", &words).unwrap(), [true, false, true, false]);
        assert!(spelling.suggest("fi", "kisssa").unwrap().contains(&"kissa".to_owned()));
    }

    fn copy_folder(from: &std::path::Path, to: &std::path::Path) {
        std::fs::create_dir_all(to).unwrap();
        for entry in std::fs::read_dir(from).unwrap() {
            let path = entry.unwrap().path();
            let target = to.join(path.file_name().unwrap());
            if path.is_dir() {
                copy_folder(&path, &target);
            } else {
                std::fs::copy(&path, &target).unwrap();
            }
        }
    }
}
