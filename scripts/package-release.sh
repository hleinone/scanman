#!/bin/bash
# Builds build/Scanman-<version>.zip for GitHub Releases and the Homebrew cask.
#
# Unsigned by default (ad-hoc). To make a release that passes
# Gatekeeper, set CODESIGN_IDENTITY to a "Developer ID Application: …" identity and
# either NOTARY_PROFILE (a notarytool keychain profile) or NOTARY_KEY, NOTARY_KEY_ID
# and NOTARY_ISSUER (an App Store Connect API key). The release workflow does this.
set -euo pipefail
cd "$(dirname "$0")/.."

version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
app="build/Scanman.app"
archive="build/Scanman-${version}.zip"
notary_archive="build/Scanman-${version}-notary.zip"
identity="${CODESIGN_IDENTITY:-}"
notary_profile="${NOTARY_PROFILE:-}"
notary_key="${NOTARY_KEY:-}"
notary_key_id="${NOTARY_KEY_ID:-}"
notary_issuer="${NOTARY_ISSUER:-}"
notarize=false

# Ad-hoc unless an identity is given; signed properly below.
CODESIGN_IDENTITY="${identity:--}" ./scripts/build-app.sh

if [[ -n "$identity" ]]; then
    echo "Signing with $identity..."
    codesign --force --options runtime --timestamp --sign "$identity" "$app/Contents/MacOS/Scanman"
    codesign --force --options runtime --timestamp --sign "$identity" "$app"
    codesign --verify --deep --strict --verbose=2 "$app"
fi

if [[ -n "$notary_profile$notary_key$notary_key_id$notary_issuer" ]]; then
    notarize=true
    if [[ -z "$identity" ]]; then
        echo "Notarization needs CODESIGN_IDENTITY." >&2
        exit 1
    fi

    rm -f "$notary_archive"
    ditto -c -k --keepParent "$app" "$notary_archive"
    echo "Submitting $notary_archive for notarization..."
    if [[ -n "$notary_profile" ]]; then
        xcrun notarytool submit "$notary_archive" --keychain-profile "$notary_profile" --wait
    else
        if [[ -z "$notary_key" || -z "$notary_key_id" || -z "$notary_issuer" ]]; then
            echo "Notarization needs NOTARY_PROFILE, or all of NOTARY_KEY, NOTARY_KEY_ID and NOTARY_ISSUER." >&2
            exit 1
        fi
        xcrun notarytool submit "$notary_archive" \
            --key "$notary_key" --key-id "$notary_key_id" --issuer "$notary_issuer" --wait
    fi
    xcrun stapler staple "$app"
    xcrun stapler validate "$app"
    rm -f "$notary_archive"
fi

rm -f "$archive"
ditto -c -k --keepParent "$app" "$archive"

# Check the app as it comes out of the archive.
verify_dir="$(mktemp -d)"
trap 'rm -rf "$verify_dir"' EXIT
ditto -x -k "$archive" "$verify_dir"
codesign --verify --deep --strict --verbose=2 "$verify_dir/Scanman.app"
if [[ "$notarize" == true ]]; then
    xcrun stapler validate "$verify_dir/Scanman.app"
    spctl --assess --type execute --verbose=4 "$verify_dir/Scanman.app"
fi

sha256="$(shasum -a 256 "$archive" | awk '{print $1}')"
echo "Archive: $archive"
echo "SHA-256: $sha256"
echo
echo "For the cask:"
echo "  version \"$version\""
echo "  sha256 \"$sha256\""
