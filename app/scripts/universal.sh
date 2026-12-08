#!/bin/sh
# Builds Scanman as a universal (arm64 + x86_64) macOS application:
#   app/scripts/universal.sh
# The result is target/universal-apple-darwin/release/bundle/macos/Scanman 2.app. Tesseract is
# linked statically (tesseract-rs), so it needs nothing from Homebrew at run time. The two
# detection models (osd, script/Latin) are fetched, checked and put in the bundle; language
# models are downloaded by the application when a set needs them.
set -eu
app=$(cd "$(dirname "$0")/.." && pwd)
root=$(cd "$app/.." && pwd)

cd "$root"
if [ ! -f target/tessdata/bundled/osd.traineddata ] || [ ! -f target/tessdata/bundled/Latin.traineddata ]; then
    cargo run -q -p scanman-ocr --bin scanman-tessdata -- bundled target/tessdata/bundled
fi

rustup target add aarch64-apple-darwin x86_64-apple-darwin >/dev/null
cd "$app"
[ -d node_modules ] || npm ci
# About's list of third-party licences and the licence texts file, from what is built.
node scripts/notices.mjs
npm run check
node_modules/.bin/tauri build --target universal-apple-darwin
echo "$root/target/universal-apple-darwin/release/bundle/macos/Scanman 2.app"
