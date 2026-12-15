use std::path::PathBuf;
use std::process::Command;

fn main() {
    println!("cargo:rerun-if-env-changed=VOIKKO_LIB_DIR");
    println!("cargo:rerun-if-env-changed=WINDRES");
    println!("cargo:rerun-if-changed=windows");
    let os = std::env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();
    let mingw = os == "windows" && std::env::var("CARGO_CFG_TARGET_ENV").as_deref() == Ok("gnu");
    if mingw {
        windows_resources();
    }
    if let Ok(dir) = std::env::var("VOIKKO_LIB_DIR") {
        // A static libvoikko.a built from source (app/scripts/spelling-release.sh for macOS,
        // spelling-release-windows.sh for Windows): nothing to install next to the helper.
        println!("cargo:rustc-link-search=native={dir}");
        println!("cargo:rustc-link-lib=static=voikko");
        if mingw {
            // MinGW-w64's C++ runtime (and the rest of MinGW's) goes in statically too, so
            // the helper is one .exe with no DLLs beside it.
            println!("cargo:rustc-link-lib=static=stdc++");
            println!("cargo:rustc-link-arg=-static");
            // libvoikko looks in the registry and the user's folders for dictionaries.
            println!("cargo:rustc-link-lib=dylib=advapi32");
            println!("cargo:rustc-link-lib=dylib=shell32");
        } else if os == "macos" {
            println!("cargo:rustc-link-lib=c++");
        } else {
            println!("cargo:rustc-link-lib=stdc++");
        }
    } else {
        // For development: libvoikko from Homebrew (`brew install libvoikko`).
        let prefix = Command::new("brew")
            .args(["--prefix", "libvoikko"])
            .output()
            .ok()
            .and_then(|o| String::from_utf8(o.stdout).ok())
            .map(|s| s.trim().to_owned())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| "/opt/homebrew".to_owned());
        println!("cargo:rustc-link-search=native={prefix}/lib");
        println!("cargo:rustc-link-lib=dylib=voikko");
    }
}

/// On Windows the helper carries a manifest that makes UTF-8 its code page: libvoikko opens
/// the dictionary with Windows' "ANSI" functions, which then take the UTF-8 path it's given,
/// so a dictionary in a folder named with letters outside the system's code page still
/// opens. Compiled with MinGW-w64's windres (`WINDRES` names another) and linked in as an
/// object file.
fn windows_resources() {
    let dir = PathBuf::from(std::env::var("CARGO_MANIFEST_DIR").expect("set by Cargo")).join("windows");
    let out = PathBuf::from(std::env::var("OUT_DIR").expect("set by Cargo")).join("scanman-spell-resources.o");
    let windres = std::env::var("WINDRES")
        .unwrap_or_else(|_| if cfg!(windows) { "windres" } else { "x86_64-w64-mingw32-windres" }.to_owned());
    let status = Command::new(&windres)
        .current_dir(&dir)
        .args(["--input-format=rc", "--output-format=coff", "-i", "scanman-spell.rc", "-o"])
        .arg(&out)
        .status()
        .unwrap_or_else(|e| panic!("couldn't run {windres} (MinGW-w64's resource compiler): {e}"));
    assert!(status.success(), "{windres} failed");
    println!("cargo:rustc-link-arg={}", out.display());
}
