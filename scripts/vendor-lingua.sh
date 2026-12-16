#!/bin/bash
# Keeps vendor/lingua, Scanman's changed copy of lingua (see vendor/lingua/README-SCANMAN.md),
# in step with upstream. The copy is made of three kinds of files:
#
#   - upstream's own files, as in the lingua crate on crates.io: LICENSE, README.md and
#     src/*.rs, without the Python and WebAssembly modules;
#   - vendor/lingua/scanman.patch, Scanman's changes to those (today only src/lib.rs);
#   - files that are Scanman's own and replace upstream's whole: Cargo.toml, src/file.rs and
#     README-SCANMAN.md (and the patch itself).
#
#   scripts/vendor-lingua.sh check
#       Rebuilds the copy from the pinned upstream version and the patch and compares it with
#       vendor/lingua. Fails if they differ, e.g. when a patched file was edited and the patch
#       not refreshed.
#   scripts/vendor-lingua.sh refresh-patch
#       Writes vendor/lingua/scanman.patch again from the copy as it is now. Run it after
#       changing an upstream file in vendor/lingua.
#   scripts/vendor-lingua.sh update <version>
#       Moves the copy to another lingua version: its upstream files, with the patch applied,
#       and the version in Cargo.toml. Then it shows what upstream changed in the files that
#       Scanman replaces (Cargo.toml, src/file.rs), to carry over by hand if needed.
#
# Each crate is checked against the SHA-256 in crates.io's index before it's used.
set -euo pipefail

cd "$(dirname "$0")/.."
VENDOR=vendor/lingua
PATCH=$VENDOR/scanman.patch
# Scanman's own files, relative to $VENDOR. Upstream's versions of these are never used.
OWN_FILES="Cargo.toml src/file.rs README-SCANMAN.md scanman.patch"
# Upstream files that are left out of the copy.
LEFT_OUT="src/python.rs src/wasm.rs"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

die() { echo "vendor-lingua: $*" >&2; exit 1; }

sha256() {
    if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1
    else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

pinned_version() {
    sed -n 's/^version = "\([^"+]*\)+scanman"$/\1/p' "$VENDOR/Cargo.toml" | head -1
}

# fetch <version>: unpacks the lingua crate of that version into $WORK/lingua-<version> and
# prints that folder.
fetch() {
    local version=$1 crate="$WORK/lingua-$1.crate" index expected actual
    index=$(curl -fsS https://index.crates.io/li/ng/lingua) || die "couldn't read lingua's entry in crates.io's index"
    expected=$(echo "$index" | grep "\"vers\":\"$version\"" | sed 's/.*"cksum":"\([0-9a-f]*\)".*/\1/' || true)
    [ -n "$expected" ] || die "lingua $version isn't on crates.io"
    curl -fsSL -o "$crate" "https://crates.io/api/v1/crates/lingua/$version/download"
    actual=$(sha256 "$crate")
    [ "$actual" = "$expected" ] || die "lingua $version: SHA-256 $actual, crates.io says $expected"
    tar -xzf "$crate" -C "$WORK"
    echo "$WORK/lingua-$version"
}

# upstream_files <crate folder>: the upstream files that go into the copy, one per line.
upstream_files() {
    (cd "$1" && { echo LICENSE; echo README.md; ls src/*.rs; }) | while read -r f; do
        case " $OWN_FILES $LEFT_OUT " in *" $f "*) ;; *) echo "$f" ;; esac
    done
}

# assemble <crate folder> <out>: upstream's files plus the patch plus Scanman's own files.
assemble() {
    local upstream=$1 out=$2 f
    mkdir -p "$out/src"
    for f in $(upstream_files "$upstream"); do cp "$upstream/$f" "$out/$f"; done
    for f in $OWN_FILES; do cp "$VENDOR/$f" "$out/$f"; done
    if ! patch -s -p1 -N -d "$out" <"$PATCH"; then
        echo "vendor-lingua: scanman.patch doesn't apply cleanly; see the .rej files in $out" >&2
        trap - EXIT
        return 1
    fi
    find "$out" -name '*.orig' -delete
}

case "${1:-}" in
check)
    version=$(pinned_version)
    [ -n "$version" ] || die "no \"<version>+scanman\" in $VENDOR/Cargo.toml"
    upstream=$(fetch "$version")
    assemble "$upstream" "$WORK/assembled"
    if diff -r "$WORK/assembled" "$VENDOR"; then
        echo "vendor/lingua is lingua $version with scanman.patch."
    else
        die "vendor/lingua differs from lingua $version with scanman.patch (diff above); run refresh-patch if the change is meant"
    fi
    ;;
refresh-patch)
    version=$(pinned_version)
    upstream=$(fetch "$version")
    {
        echo "Scanman's changes to lingua $version's own files (vendor/lingua/README-SCANMAN.md)."
        echo "Written by scripts/vendor-lingua.sh refresh-patch; don't edit by hand."
        echo
        for f in $(upstream_files "$upstream"); do
            [ -f "$VENDOR/$f" ] || die "$VENDOR/$f is missing; add it to LEFT_OUT if it's left out on purpose"
            diff -u --label "a/$f" --label "b/$f" "$upstream/$f" "$VENDOR/$f" || true
        done
    } >"$WORK/scanman.patch"
    mv "$WORK/scanman.patch" "$PATCH"
    echo "Wrote $PATCH."
    ;;
update)
    new=${2:-}
    [ -n "$new" ] || die "usage: $0 update <version>"
    old=$(pinned_version)
    old_upstream=$(fetch "$old")
    new_upstream=$(fetch "$new")
    assemble "$new_upstream" "$WORK/assembled" || exit 1
    sed -i.bak "s/^version = \"$old+scanman\"$/version = \"$new+scanman\"/; s/A copy of lingua $old /A copy of lingua $new /" \
        "$WORK/assembled/Cargo.toml"
    rm "$WORK/assembled/Cargo.toml.bak"
    for f in $(upstream_files "$old_upstream"); do rm -f "$VENDOR/$f"; done
    cp -R "$WORK/assembled/." "$VENDOR/"
    echo "vendor/lingua is now lingua $new with scanman.patch."
    echo
    echo "What upstream changed in the files Scanman replaces (carry over what applies):"
    diff -u --label "lingua $old Cargo.toml" --label "lingua $new Cargo.toml" \
        "$old_upstream/Cargo.toml.orig" "$new_upstream/Cargo.toml.orig" || true
    diff -u --label "lingua $old src/file.rs" --label "lingua $new src/file.rs" \
        "$old_upstream/src/file.rs" "$new_upstream/src/file.rs" || true
    echo
    echo "Then: update README-SCANMAN.md's version, build, and run the tests (cargo test -p scanman-ocr)."
    ;;
*)
    sed -n '2,/^set -e/p' "$0" | sed '$d; s/^# \{0,1\}//'
    exit 2
    ;;
esac
