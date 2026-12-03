#!/bin/sh
# Builds a universal (arm64 + x86_64) spike app with a static libvoikko and its Finnish
# dictionary inside the bundle, so it needs nothing from Homebrew at run time.
#   spikes/tauri/scripts/universal.sh WORK_DIR
# WORK_DIR gets the libvoikko source, its builds and a copy of the dictionary. The dictionary
# is copied from Homebrew's libvoikko (brew install libvoikko), which builds it from voikko-fi.
set -eu
work=$(mkdir -p "$1" && cd "$1" && pwd)
here=$(cd "$(dirname "$0")/.." && pwd)
version=4.3.3
sha=d1162965c61de44f72162fd87ec1394bd4f90f87bc8152d13fe4ae692fdc73fa

cd "$work"
if [ ! -d "libvoikko-$version" ]; then
    curl -sSfLO "https://www.puimula.org/voikko-sources/libvoikko/libvoikko-$version.tar.gz"
    echo "$sha  libvoikko-$version.tar.gz" | shasum -a 256 -c
    tar xzf "libvoikko-$version.tar.gz"
fi
for arch in arm64 x86_64; do
    host=$([ $arch = arm64 ] && echo aarch64 || echo x86_64)-apple-darwin
    mkdir -p "build-$arch" && (cd "build-$arch" &&
        "../libvoikko-$version/configure" --host=$host --prefix="$work/install-$arch" \
            --disable-shared --enable-static --disable-hfst \
            CC="clang -arch $arch" CXX="clang++ -arch $arch" \
            CFLAGS="-O2 -mmacosx-version-min=11.0" CXXFLAGS="-O2 -mmacosx-version-min=11.0" >/dev/null &&
        make -j8 >/dev/null && make install >/dev/null)
done
mkdir -p universal/lib
lipo -create install-arm64/lib/libvoikko.a install-x86_64/lib/libvoikko.a -output universal/lib/libvoikko.a

rm -rf dict && cp -R "$(brew --prefix libvoikko)/lib/voikko" dict && chmod -R u+w dict

rustup target add aarch64-apple-darwin x86_64-apple-darwin >/dev/null
cd "$here"
VOIKKO_LIB_DIR="$work/universal/lib" ui/node_modules/.bin/tauri build --target universal-apple-darwin \
    --config "{\"bundle\":{\"resources\":{\"$work/dict/\":\"voikko/\"}}}"
