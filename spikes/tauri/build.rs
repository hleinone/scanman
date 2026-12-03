fn main() {
    // libvoikko comes from Homebrew; voikko-rs links it by name only.
    let prefix = std::process::Command::new("brew")
        .args(["--prefix", "libvoikko"])
        .output()
        .ok()
        .and_then(|o| String::from_utf8(o.stdout).ok())
        .map(|s| s.trim().to_owned())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "/opt/homebrew".to_owned());
    println!("cargo:rustc-link-search=native={prefix}/lib");
    tauri_build::build()
}
