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

## Keeping up with upstream

`scripts/vendor-lingua.sh` keeps this copy in step with lingua on crates.io. The copy is
upstream's `LICENSE`, `README.md` and `src/*.rs` (without `python.rs` and `wasm.rs`), with
`scanman.patch` applied (today only `src/lib.rs`), plus the files that are Scanman's own:
`Cargo.toml`, `src/file.rs` and this file.

- `scripts/vendor-lingua.sh check` rebuilds the copy from the pinned version and the patch and
  fails if it differs from what's here.
- After changing an upstream file here, `scripts/vendor-lingua.sh refresh-patch` writes the
  patch again. Don't edit `scanman.patch` by hand.
- `scripts/vendor-lingua.sh update <version>` moves to another lingua version. If the patch
  doesn't apply, nothing here changes and the rejects are shown. Otherwise it then shows what
  upstream changed in `Cargo.toml` and `src/file.rs`, to carry over by hand. Then update the
  version at the top of this file, build, and run `cargo test -p scanman-ocr`.

The language model files are a separate thing, pinned with Scanman's language packs.
