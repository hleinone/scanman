#!/bin/sh
# Builds the spelling helper for Windows, ready to upload to Scanman's release spell-helper-1
# beside the macOS one. Runs on Linux (Ubuntu 24.04; GitHub Actions' Windows workflow runs it
# for every push) with MinGW-w64, autotools and Rust's x86_64-pc-windows-gnu target:
#   sudo apt-get install mingw-w64 autoconf automake libtool pkg-config
#   rustup default 1.100.1   (from 1.101 on the helper crashes with Binutils before 2.44)
#   rustup target add x86_64-pc-windows-gnu
#   app/scripts/spelling-release-windows.sh WORK_DIR OUT_DIR
#
#   scanman-spell-1-windows-x64.tar.gz
#     scanman-spell.exe (x86-64, libvoikko and MinGW-w64's runtime linked in statically, so
#     it needs only Windows' own DLLs), scanman-spell-LICENSE (GPL-2.0-or-later) and
#     scanman-spell-SOURCE.txt (where its source is).
#
# The helper isn't signed (nor is the Windows installer yet). The Finnish dictionary is the
# same file on every system: spelling-release.sh makes it, on the Mac.
#
# LIBVOIKKO_SOURCE may name a libvoikko 4.3.3 source folder that has its configure script, to
# use instead of the release tarball (which is downloaded and checked otherwise).
#
# WORK_DIR gets the libvoikko source and its build. The archive is made the same way each
# time (sorted, no dates or owners). Prints its SHA-256 and size, for
# crates/scanman-ocr/src/spelling.rs. The helper's source notice names this checkout's commit:
# push it before uploading.
set -eu
[ $# = 2 ] || { echo "usage: $0 WORK_DIR OUT_DIR" >&2; exit 2; }
work=$(mkdir -p "$1" && cd "$1" && pwd)
out=$(mkdir -p "$2" && cd "$2" && pwd)
root=$(cd "$(dirname "$0")/../.." && pwd)
version=4.3.3
sha=d1162965c61de44f72162fd87ec1394bd4f90f87bc8152d13fe4ae692fdc73fa
host=x86_64-w64-mingw32
target=x86_64-pc-windows-gnu
helper=scanman-spell-1-windows-x64.tar.gz

cd "$work"
if [ -n "${LIBVOIKKO_SOURCE:-}" ]; then
    source=$(cd "$LIBVOIKKO_SOURCE" && pwd)
    origin="a source folder of libvoikko $version (LIBVOIKKO_SOURCE)"
else
    if [ ! -d "libvoikko-$version" ]; then
        curl -sSfLO "https://www.puimula.org/voikko-sources/libvoikko/libvoikko-$version.tar.gz"
        echo "$sha  libvoikko-$version.tar.gz" | sha256sum -c >/dev/null
        tar xzf "libvoikko-$version.tar.gz"
    fi
    source="$work/libvoikko-$version"
    origin="https://www.puimula.org/voikko-sources/libvoikko/libvoikko-$version.tar.gz
  (SHA-256 $sha)"
fi
if [ ! -f "install-windows/lib/libvoikko.a" ]; then
    mkdir -p build-windows && (cd build-windows &&
        "$source/configure" --host=$host --prefix="$work/install-windows" \
            --disable-shared --enable-static --disable-hfst \
            CFLAGS=-O2 CXXFLAGS=-O2 >/dev/null &&
        make -j"$(nproc)" >/dev/null && make install >/dev/null)
fi

cd "$root"
rustup target add $target >/dev/null
VOIKKO_LIB_DIR="$work/install-windows/lib" \
    CARGO_TARGET_X86_64_PC_WINDOWS_GNU_LINKER=$host-gcc \
    cargo build -q --release --locked -p scanman-spell --target $target
mkdir -p "$work/helper"
cp target/$target/release/scanman-spell.exe "$work/helper/scanman-spell.exe"
# Only Windows' own DLLs: no libstdc++, libgcc or libwinpthread beside it.
extra=$($host-objdump -p "$work/helper/scanman-spell.exe" | sed -n 's/^.*DLL Name: //p' |
    grep -viE '^(kernel32|advapi32|shell32|msvcrt|ntdll|bcryptprimitives|api-ms-win-.*)\.dll$' || true)
if [ -n "$extra" ]; then
    echo "the helper needs DLLs Windows doesn't have: $extra" >&2
    exit 1
fi
commit=$(git rev-parse HEAD)
git diff --quiet HEAD -- crates/scanman-spell || echo "note: crates/scanman-spell has changes not in $commit" >&2
gcc_version=$($host-gcc -dumpversion)
cat > "$work/helper/SOURCE.txt" <<EOF
scanman-spell, Scanman's spelling helper, for Windows (x86-64). GPL-2.0-or-later
(scanman-spell-LICENSE).

Its source: https://github.com/hleinone/scanman/tree/$commit/crates/scanman-spell
Built by app/scripts/spelling-release-windows.sh at that commit, with MinGW-w64's GCC
$gcc_version and Rust's $target target.

It is linked with:
- libvoikko $version (GPL-2.0-or-later; parts also under other licences, see its
  LICENSE.CORE): $origin, built with --disable-shared --enable-static --disable-hfst.
- spellbook 0.4 (MPL-2.0): https://crates.io/crates/spellbook
- serde and serde_json (MIT OR Apache-2.0), and the Rust standard library (MIT OR
  Apache-2.0); the exact versions are in the repository's Cargo.lock at that commit.
- GCC's C++ library and runtime (GPL-3.0 with the GCC Runtime Library Exception) and the
  MinGW-w64 runtime (its own permissive licences: ZPL-2.1, MIT and public domain parts), as
  Ubuntu packages them in mingw-w64: https://www.mingw-w64.org/, https://gcc.gnu.org/

Scanman itself (MIT) starts this program and talks to it over pipes; it isn't linked with it.
EOF

# The archive: sorted, no dates, no owners, files 0644, the helper 0755.
python3 -I - "$out/$helper" \
    "$work/helper/scanman-spell.exe:scanman-spell.exe:755" \
    "$root/crates/scanman-spell/LICENSE:scanman-spell-LICENSE:644" \
    "$work/helper/SOURCE.txt:scanman-spell-SOURCE.txt:644" <<'EOF'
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
echo "$helper $(sha256sum "$out/$helper" | cut -c1-64) $(wc -c < "$out/$helper" | tr -d ' ')"
