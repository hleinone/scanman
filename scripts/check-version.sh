#!/bin/sh
# Checks that the application's version is the same everywhere it's written, and prints it:
#   scripts/check-version.sh [TAG]
# The places: app/src-tauri/tauri.conf.json (the bundle's version), the workspace's Cargo.toml,
# app/package.json and app/package-lock.json. With TAG (v1.2.3), the tag must be v<version>.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

version=$(node -p 'require("./app/src-tauri/tauri.conf.json").version')
cargo=$(sed -n '/^\[workspace.package\]/,/^\[/s/^version = "\(.*\)"$/\1/p' Cargo.toml)
package=$(node -p 'require("./app/package.json").version')
lock=$(node -p 'const l = require("./app/package-lock.json"); l.version + " " + l.packages[""].version')

failed=0
[ "$cargo" = "$version" ] || { echo "Cargo.toml has version $cargo, tauri.conf.json $version" >&2; failed=1; }
[ "$package" = "$version" ] || { echo "app/package.json has version $package, tauri.conf.json $version" >&2; failed=1; }
[ "$lock" = "$version $version" ] || { echo "app/package-lock.json has version $lock, tauri.conf.json $version" >&2; failed=1; }
if [ $# -gt 0 ] && [ "$1" != "v$version" ]; then
    echo "The tag $1 isn't v$version, the application's version" >&2
    failed=1
fi
[ $failed = 0 ] || exit 1
echo "$version"
