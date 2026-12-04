# lingua 1.8.0, changed for Scanman

A copy of [lingua-rs](https://github.com/pemistahl/lingua-rs) 1.8.0 by Peter M. Stahl,
Apache License 2.0 (`LICENSE`). Upstream compiles each language's models into the program
through its `lingua-<language>-language-model` crate, about 5 MB per language for each
architecture. Scanman downloads each language's models with its text recognition model, so
this copy reads them from a folder instead:

- `src/file.rs` is rewritten: `set_models_directory(dir)` sets where models are read
  from, `<dir>/<ISO 639-1 code>/{ngrams,unique-ngrams,mostcommon-ngrams}.fst`, which are
  the files of the language model crate's `models` folder (version 1.3.0). A language whose
  files aren't there has no model.
- `src/lib.rs` exports `set_models_directory` and `language_models_directory`, and drops the
  Python and WebAssembly modules.
- `Cargo.toml`: no language model crates and no `include_dir`; the language features only
  make their `Language` variants exist. The Python, WebAssembly, binaries, tests and
  benchmarks are left out.

Everything else is unchanged. Detection works exactly as upstream for the languages whose
files are present.
