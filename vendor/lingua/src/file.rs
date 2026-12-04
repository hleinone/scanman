/*
 * Copyright © 2020-present Peter M. Stahl pemistahl@gmail.com
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either expressed or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

// Changed for Scanman: the language models are read from a folder set at run time
// (`set_models_directory`), one subfolder per language named by its ISO 639-1 code, holding
// the files of that language's `lingua-<language>-language-model` crate's `models` folder.
// Upstream compiles them in with `include_dir`. A language whose files aren't there has no
// model, as if its feature were off.

use crate::detector::{CountModelFst, LanguageModelFst};
use crate::language::Language;
use std::borrow::Cow;
use std::io::{Error, ErrorKind};
use std::path::PathBuf;
use std::sync::RwLock;

static MODELS_DIRECTORY: RwLock<Option<PathBuf>> = RwLock::new(None);

/// Sets the folder the language models are read from: `<directory>/<ISO 639-1 code>/`, for
/// example `<directory>/fi/ngrams.fst`. Models already loaded stay loaded.
pub fn set_models_directory(directory: PathBuf) {
    *MODELS_DIRECTORY.write().unwrap() = Some(directory);
}

/// The folder a language's model files are read from, once `set_models_directory` was called.
pub fn language_models_directory(language: Language) -> Option<PathBuf> {
    let directory = MODELS_DIRECTORY.read().unwrap().clone()?;
    Some(directory.join(language.iso_code_639_1().to_string()))
}

fn read_model_file(language: Language, file_name: &str) -> std::io::Result<Vec<u8>> {
    let directory = language_models_directory(language).ok_or(ErrorKind::NotFound)?;
    std::fs::read(directory.join(file_name))
}

fn invalid(e: fst::Error) -> Error {
    Error::new(ErrorKind::InvalidData, e)
}

pub(crate) fn read_probability_model_data_file(
    language: Language,
    file_name: &str,
) -> std::io::Result<LanguageModelFst> {
    let bytes = read_model_file(language, file_name)?;
    fst::Map::new(Cow::Owned(bytes)).map_err(invalid)
}

pub(crate) fn read_count_model_data_file(
    language: Language,
    file_name: &str,
) -> std::io::Result<CountModelFst> {
    let bytes = read_model_file(language, file_name)?;
    fst::Set::new(Cow::Owned(bytes)).map_err(invalid)
}

/// Upstream reads the test data compiled in with the models; Scanman doesn't ship it.
pub(crate) fn read_test_data_file(_language: Language, _file_name: &str) -> std::io::Result<&'static str> {
    Err(ErrorKind::NotFound.into())
}
