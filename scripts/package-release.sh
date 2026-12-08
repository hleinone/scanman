#!/bin/bash
# Builds target/release-package/Scanman-2-<version>.zip, the archive of "Scanman 2.app"
# (universal: arm64 + x86_64) for GitHub Releases and the Homebrew cask. The release workflow
# runs this; it does the same on a Mac:
#   scripts/package-release.sh
#
# - Checks that the version is the same everywhere (scripts/check-version.sh; with
#   RELEASE_TAG, that the tag is v<version>).
# - Runs the Rust tests (all of the workspace; the spelling helper's need Homebrew's libvoikko,
#   brew install libvoikko) and the window's checks and tests; set SKIP_TESTS=1 to leave them
#   out.
# - Builds with app/scripts/universal.sh: the bundled detection models, the third-party
#   notices, the universal application.
# - Signs it with CODESIGN_IDENTITY ("Developer ID Application: …"), with the hardened
#   runtime and a secure timestamp. Without it, the application is signed ad hoc, which is
#   only for trying the package out: Gatekeeper refuses such a download.
# - Notarizes and staples it when NOTARY_PROFILE (a notarytool keychain profile) or all of
#   NOTARY_KEY (an App Store Connect API key's .p8 file), NOTARY_KEY_ID and NOTARY_ISSUER
#   are set.
# - Zips it with ditto, unzips the archive into a temporary folder and checks the copy there:
#   its signature and, when notarized, its staple and Gatekeeper's verdict.
# - Prints the archive's SHA-256 and the cask's version and sha256 lines.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

version=$(scripts/check-version.sh ${RELEASE_TAG:+"$RELEASE_TAG"})
app_name="Scanman 2.app"
app="target/universal-apple-darwin/release/bundle/macos/$app_name"
out="target/release-package"
archive="$out/Scanman-2-$version.zip"
identity="${CODESIGN_IDENTITY:-}"
notary_profile="${NOTARY_PROFILE:-}"
notary_key="${NOTARY_KEY:-}"
notary_key_id="${NOTARY_KEY_ID:-}"
notary_issuer="${NOTARY_ISSUER:-}"
notarize=false
if [[ -n "$notary_profile$notary_key$notary_key_id$notary_issuer" ]]; then
    notarize=true
    if [[ -z "$identity" ]]; then
        echo "Notarization needs CODESIGN_IDENTITY." >&2
        exit 1
    fi
    if [[ -z "$notary_profile" && ( -z "$notary_key" || -z "$notary_key_id" || -z "$notary_issuer" ) ]]; then
        echo "Notarization needs NOTARY_PROFILE, or all of NOTARY_KEY, NOTARY_KEY_ID and NOTARY_ISSUER." >&2
        exit 1
    fi
fi
if [[ -z "$identity" ]]; then
    echo "warning: no CODESIGN_IDENTITY: the application is signed ad hoc, Gatekeeper will refuse it." >&2
fi

if [[ "${SKIP_TESTS:-}" != 1 ]]; then
    # The tests' own build of the window's crate needs the bundle's resources to be there.
    [[ -f target/tessdata/bundled/osd.traineddata && -f target/tessdata/bundled/Latin.traineddata ]] ||
        cargo run -q -p scanman-ocr --bin scanman-tessdata -- bundled target/tessdata/bundled
    (cd app && { [[ -d node_modules ]] || npm ci; } && node scripts/notices.mjs)
    cargo test --workspace --locked
fi

# Tauri signs the bundle (hardened runtime, secure timestamp) with this identity; "-" is ad hoc.
# Notarization is done below, not by Tauri, so both kinds of notary credentials work.
rm -rf "$app"
env -u APPLE_API_KEY -u APPLE_API_ISSUER -u APPLE_API_KEY_PATH -u APPLE_ID -u APPLE_PASSWORD \
    APPLE_SIGNING_IDENTITY="${identity:--}" app/scripts/universal.sh

codesign --verify --deep --strict --verbose=2 "$app"
if [[ -n "$identity" ]]; then
    details=$(codesign -dvv "$app" 2>&1)
    grep -q "flags=.*runtime" <<<"$details" || { echo "The application isn't signed with the hardened runtime." >&2; exit 1; }
    grep -q "^Timestamp=" <<<"$details" || { echo "The application's signature has no secure timestamp." >&2; exit 1; }
fi

mkdir -p "$out"
if [[ "$notarize" == true ]]; then
    notary_archive="$out/Scanman-2-$version-notary.zip"
    rm -f "$notary_archive"
    ditto -c -k --keepParent "$app" "$notary_archive"
    echo "Submitting $notary_archive for notarization..."
    if [[ -n "$notary_profile" ]]; then
        xcrun notarytool submit "$notary_archive" --keychain-profile "$notary_profile" --wait
    else
        xcrun notarytool submit "$notary_archive" \
            --key "$notary_key" --key-id "$notary_key_id" --issuer "$notary_issuer" --wait
    fi
    rm -f "$notary_archive"
    xcrun stapler staple "$app"
    xcrun stapler validate "$app"
fi

rm -f "$archive"
ditto -c -k --keepParent "$app" "$archive"

# The application as it comes out of the archive.
verify_dir=$(mktemp -d)
trap 'rm -rf "$verify_dir"' EXIT
ditto -x -k "$archive" "$verify_dir"
codesign --verify --deep --strict --verbose=2 "$verify_dir/$app_name"
if [[ "$notarize" == true ]]; then
    xcrun stapler validate "$verify_dir/$app_name"
    spctl --assess --type execute --verbose=4 "$verify_dir/$app_name"
fi

sha256=$(shasum -a 256 "$archive" | awk '{print $1}')
echo "Archive: $archive"
echo "SHA-256: $sha256"
echo
echo "For the cask:"
echo "  version \"$version\""
echo "  sha256 \"$sha256\""
