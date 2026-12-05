#!/bin/sh
# Puts a spelling helper and the Finnish dictionary where Scanman looks for them, until they
# come with the language pack downloads:
#   app/scripts/spelling-dev.sh
# The helper is built against Homebrew's libvoikko (brew install libvoikko), so it runs on
# this Mac only; the dictionary is Homebrew's voikko-fi. Both go into the spelling folder of
# Scanman 2's downloads (~/Library/Application Support/me.hleinone.Scanman2/tessdata/spelling).
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
spelling="$HOME/Library/Application Support/me.hleinone.Scanman2/tessdata/spelling"

cd "$root"
cargo build -q --release -p scanman-spell
mkdir -p "$spelling"
cp target/release/scanman-spell "$spelling/scanman-spell"
rm -rf "$spelling/fi"
cp -R "$(brew --prefix libvoikko)/lib/voikko" "$spelling/fi"
chmod -R u+w "$spelling/fi"
echo "$spelling"
