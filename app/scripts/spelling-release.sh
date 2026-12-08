#!/bin/sh
# Builds the two files the spelling part of the language packs downloads from Scanman's own
# GitHub releases, ready to upload:
#   CODESIGN_IDENTITY="Developer ID Application: …" app/scripts/spelling-release.sh WORK_DIR OUT_DIR
#   app/scripts/spelling-release.sh --unsigned WORK_DIR OUT_DIR   (only for trying it out)
#
#   scanman-spell-1-macos-universal.tar.gz (release spell-helper-1)
#     scanman-spell (arm64 + x86_64, a static libvoikko inside), scanman-spell-LICENSE
#     (GPL-2.0-or-later) and scanman-spell-SOURCE.txt (where its source is).
#   voikko-fi-2.5.tar.gz (release spell-data-1)
#     Voikko's Finnish dictionary 2.5 (5/mor-standard/), COPYING (GPL-2.0-or-later) and
#     SOURCE.txt. The dictionary files are Homebrew's libvoikko's (brew install libvoikko),
#     which builds them from voikko-fi 2.5.
#
# The helper is signed with CODESIGN_IDENTITY (a Developer ID Application identity), with the
# hardened runtime and a secure timestamp; without one the script stops, unless --unsigned is
# given (an archive made so is not for release). It is notarized too when NOTARY_PROFILE (a
# notarytool keychain profile) or all of NOTARY_KEY (an App Store Connect API key's .p8 file),
# NOTARY_KEY_ID and NOTARY_ISSUER are set. (A lone program can't be stapled: Gatekeeper looks
# its notarization up online.)
#
# WORK_DIR gets the libvoikko source and its builds. The archives are made the same way each
# time (sorted, no dates or owners), so only the helper's own bytes can change between runs;
# its signature's timestamp changes with every signing. Prints each file's SHA-256 and size,
# for crates/scanman-ocr/src/spelling.rs. The helper's source notice names this checkout's
# commit: push it before uploading.
#
# Upload the archives as pre-releases (README, Releasing), so that the application's own
# release stays the latest one, which the Homebrew cask's livecheck follows.
set -eu
unsigned=false
if [ "${1:-}" = "--unsigned" ]; then
    unsigned=true
    shift
fi
[ $# = 2 ] || { echo "usage: $0 [--unsigned] WORK_DIR OUT_DIR" >&2; exit 2; }
identity="${CODESIGN_IDENTITY:-}"
notary_profile="${NOTARY_PROFILE:-}"
notary_key="${NOTARY_KEY:-}"
notary_key_id="${NOTARY_KEY_ID:-}"
notary_issuer="${NOTARY_ISSUER:-}"
if [ -z "$identity" ] && [ $unsigned = false ]; then
    echo "Set CODESIGN_IDENTITY to a Developer ID Application identity, or give --unsigned for an archive that isn't for release." >&2
    exit 1
fi
if [ -n "$notary_profile$notary_key$notary_key_id$notary_issuer" ]; then
    [ -n "$identity" ] || { echo "Notarization needs CODESIGN_IDENTITY." >&2; exit 1; }
    if [ -z "$notary_profile" ] && { [ -z "$notary_key" ] || [ -z "$notary_key_id" ] || [ -z "$notary_issuer" ]; }; then
        echo "Notarization needs NOTARY_PROFILE, or all of NOTARY_KEY, NOTARY_KEY_ID and NOTARY_ISSUER." >&2
        exit 1
    fi
fi
work=$(mkdir -p "$1" && cd "$1" && pwd)
out=$(mkdir -p "$2" && cd "$2" && pwd)
root=$(cd "$(dirname "$0")/../.." && pwd)
version=4.3.3
sha=d1162965c61de44f72162fd87ec1394bd4f90f87bc8152d13fe4ae692fdc73fa
fi_version=2.5
helper=scanman-spell-1-macos-universal.tar.gz

cd "$work"
if [ ! -d "libvoikko-$version" ]; then
    curl -sSfLO "https://www.puimula.org/voikko-sources/libvoikko/libvoikko-$version.tar.gz"
    echo "$sha  libvoikko-$version.tar.gz" | shasum -a 256 -c >/dev/null
    tar xzf "libvoikko-$version.tar.gz"
fi
for arch in arm64 x86_64; do
    [ -f "install-$arch/lib/libvoikko.a" ] && continue
    host=$([ $arch = arm64 ] && echo aarch64 || echo x86_64)-apple-darwin
    mkdir -p "build-$arch" && (cd "build-$arch" &&
        "../libvoikko-$version/configure" --host=$host --prefix="$work/install-$arch" \
            --disable-shared --enable-static --disable-hfst \
            CC="clang -arch $arch" CXX="clang++ -arch $arch" \
            CFLAGS="-O2 -mmacosx-version-min=11.0" CXXFLAGS="-O2 -mmacosx-version-min=11.0" >/dev/null &&
        make -j8 >/dev/null && make install >/dev/null)
done
mkdir -p universal/lib helper
lipo -create install-arm64/lib/libvoikko.a install-x86_64/lib/libvoikko.a -output universal/lib/libvoikko.a

# The helper, for both architectures, against the static libvoikko.
rustup target add aarch64-apple-darwin x86_64-apple-darwin >/dev/null
cd "$root"
for target in aarch64-apple-darwin x86_64-apple-darwin; do
    VOIKKO_LIB_DIR="$work/universal/lib" MACOSX_DEPLOYMENT_TARGET=11.0 \
        cargo build -q --release -p scanman-spell --target $target
done
lipo -create target/aarch64-apple-darwin/release/scanman-spell target/x86_64-apple-darwin/release/scanman-spell \
    -output "$work/helper/scanman-spell"
if otool -L "$work/helper/scanman-spell" | grep -q voikko; then
    echo "the helper still links a libvoikko dylib" >&2
    exit 1
fi
if [ -n "$identity" ]; then
    codesign --force --options runtime --timestamp --identifier me.hleinone.scanman-spell \
        --sign "$identity" "$work/helper/scanman-spell"
    codesign --verify --strict --verbose=2 "$work/helper/scanman-spell"
    if [ -n "$notary_profile$notary_key" ]; then
        rm -f "$work/scanman-spell-notary.zip"
        ditto -c -k "$work/helper/scanman-spell" "$work/scanman-spell-notary.zip"
        if [ -n "$notary_profile" ]; then
            xcrun notarytool submit "$work/scanman-spell-notary.zip" --keychain-profile "$notary_profile" --wait
        else
            xcrun notarytool submit "$work/scanman-spell-notary.zip" \
                --key "$notary_key" --key-id "$notary_key_id" --issuer "$notary_issuer" --wait
        fi
        rm -f "$work/scanman-spell-notary.zip"
    fi
else
    echo "warning: the helper is unsigned (--unsigned): don't upload this archive." >&2
fi
commit=$(git rev-parse HEAD)
git diff --quiet HEAD -- crates/scanman-spell || echo "note: crates/scanman-spell has changes not in $commit" >&2
cat > "$work/helper/SOURCE.txt" <<EOF
scanman-spell, Scanman's spelling helper. GPL-2.0-or-later (scanman-spell-LICENSE).

Its source: https://github.com/hleinone/scanman/tree/$commit/crates/scanman-spell

It is linked with:
- libvoikko $version (GPL-2.0-or-later; parts also under other licences, see its
  LICENSE.CORE): https://www.puimula.org/voikko-sources/libvoikko/libvoikko-$version.tar.gz
  (SHA-256 $sha), built with --disable-shared --enable-static --disable-hfst.
- spellbook 0.4 (MPL-2.0): https://crates.io/crates/spellbook
- serde and serde_json (MIT OR Apache-2.0), and the Rust standard library (MIT OR
  Apache-2.0); the exact versions are in the repository's Cargo.lock at that commit.

Scanman itself (MIT) starts this program and talks to it over pipes; it isn't linked with it.
EOF

# The Finnish dictionary.
dict="$(brew --prefix libvoikko)/lib/voikko/5/mor-standard"
grep -q "^SM-Version: $fi_version\$" "$dict/index.txt" || { echo "Homebrew's voikko-fi isn't $fi_version" >&2; exit 1; }
cat > "$work/SOURCE-fi.txt" <<EOF
Voikko's Finnish dictionary (voikko-fi) $fi_version, as compiled by libvoikko $version's build in
Homebrew: the 5/mor-standard/ folder. GPL-2.0-or-later (COPYING).

Its source: https://www.puimula.org/voikko-sources/voikko-fi/voikko-fi-$fi_version.tar.gz
(also https://github.com/voikko/corevoikko, voikko-fi/).
EOF

# Archives: sorted, no dates, no owners, files 0644, the helper 0755.
pack() {
    python3 -I - "$@" <<'EOF'
import gzip, io, sys, tarfile
out, entries = sys.argv[1], sys.argv[2:]
data = io.BytesIO()
with tarfile.open(fileobj=data, mode="w", format=tarfile.PAX_FORMAT) as tar:
    for entry in sorted(entries, key=lambda e: e.split(":")[1]):
        source, name, mode = entry.split(":")
        body = open(source, "rb").read()
        info = tarfile.TarInfo(name)
        info.size, info.mode, info.mtime = len(body), int(mode, 8), 0
        info.uid = info.gid = 0
        info.uname = info.gname = ""
        tar.addfile(info, io.BytesIO(body))
with open(out, "wb") as f, gzip.GzipFile(fileobj=f, mode="wb", mtime=0, filename="") as gz:
    gz.write(data.getvalue())
EOF
}
pack "$out/$helper" \
    "$work/helper/scanman-spell:scanman-spell:755" \
    "$root/crates/scanman-spell/LICENSE:scanman-spell-LICENSE:644" \
    "$work/helper/SOURCE.txt:scanman-spell-SOURCE.txt:644"
pack "$out/voikko-fi-$fi_version.tar.gz" \
    "$dict/index.txt:5/mor-standard/index.txt:644" \
    "$dict/mor.vfst:5/mor-standard/mor.vfst:644" \
    "$dict/autocorr.vfst:5/mor-standard/autocorr.vfst:644" \
    "$root/crates/scanman-spell/LICENSE:COPYING:644" \
    "$work/SOURCE-fi.txt:SOURCE.txt:644"

for f in "$helper" "voikko-fi-$fi_version.tar.gz"; do
    echo "$f $(shasum -a 256 "$out/$f" | cut -c1-64) $(wc -c < "$out/$f" | tr -d ' ')"
done
