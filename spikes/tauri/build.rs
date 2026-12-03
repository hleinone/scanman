fn main() {
    println!("cargo:rerun-if-env-changed=VOIKKO_LIB_DIR");
    if let Ok(dir) = std::env::var("VOIKKO_LIB_DIR") {
        // A static (possibly universal) libvoikko.a built from source: no dylib to ship.
        println!("cargo:rustc-link-search=native={dir}");
        println!("cargo:rustc-link-lib=c++");
    } else {
        // libvoikko from Homebrew (arm64 only); voikko-rs links it by name only.
        let prefix = std::process::Command::new("brew")
            .args(["--prefix", "libvoikko"])
            .output()
            .ok()
            .and_then(|o| String::from_utf8(o.stdout).ok())
            .map(|s| s.trim().to_owned())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| "/opt/homebrew".to_owned());
        println!("cargo:rustc-link-search=native={prefix}/lib");
    }
    tauri_build::build()
}
