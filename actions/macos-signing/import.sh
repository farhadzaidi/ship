#!/bin/bash
# Imports Developer ID identities into a keychain of this run's own and decodes the notary key.
# Leaves $RUNNER_TEMP/ship-signing/ for macos-signing-cleanup: the keychain, the key, and the
# user's original keychain search list.
set -euo pipefail

[[ "$(uname -s)" == Darwin ]] || { echo "::error::macOS signing runs on macOS runners only."; exit 1; }

work="${RUNNER_TEMP:?}/ship-signing"
mkdir -p "$work"
chmod 700 "$work"
keychain=""
keychain_password=""

output() {
    echo "$1=$2" >>"$GITHUB_OUTPUT"
}

make_keychain() {
    [[ -z "$keychain" ]] || return 0
    keychain="$work/signing.keychain-db"
    keychain_password="$(uuidgen)"
    security list-keychains -d user | tr -d '" ' >"$work/original-keychains"
    security create-keychain -p "$keychain_password" "$keychain"
    # No automatic locking during a long build.
    security set-keychain-settings "$keychain"
    security unlock-keychain -p "$keychain_password" "$keychain"
    # shellcheck disable=SC2046 # one keychain path per line, none with spaces on runners
    security list-keychains -d user -s "$keychain" $(cat "$work/original-keychains")
}

# Imports the base64 .p12 in $1 for the tools listed after it.
import_p12() {
    local p12="$1" tool
    shift
    make_keychain
    local tools=()
    for tool in "$@"; do tools+=(-T "$tool"); done
    base64 --decode <<<"$p12" >"$work/certificate.p12"
    security import "$work/certificate.p12" -k "$keychain" -P "$CERTIFICATE_PASSWORD" "${tools[@]}" >/dev/null
    rm -f "$work/certificate.p12"
    # Let Apple's tools use the keys without a prompt.
    security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$keychain_password" "$keychain" >/dev/null
}

# The keychain's first identity of kind $1 under policy $2, of $TEAM_ID's team when set:
# its SHA-1, a tab, and its name.
identity() {
    security find-identity -v -p "$2" "$keychain" |
        awk -v kind="\"$1: " -v team="(${TEAM_ID:-})" '
            !found && index($0, kind) && (team == "()" || index($0, team)) {
                hash = $2; sub(/^[^"]*"/, ""); sub(/"[^"]*$/, ""); print hash "\t" $0; found = 1
            }'
}

if [[ -n "$CERTIFICATE_P12$INSTALLER_CERTIFICATE_P12" && -z "$CERTIFICATE_PASSWORD" ]]; then
    echo "::error::A certificate is set without its password."
    exit 1
fi

signing=none
sign_identity=""
if [[ -n "$CERTIFICATE_P12" ]]; then
    import_p12 "$CERTIFICATE_P12" /usr/bin/codesign /usr/bin/security
    sign_identity="$(identity "Developer ID Application" codesigning | cut -f1)"
    if [[ -z "$sign_identity" ]]; then
        echo "::error::The application certificate holds no valid Developer ID Application identity${TEAM_ID:+ for team $TEAM_ID}."
        exit 1
    fi
    signing=developer-id
fi

installer_signing=none
installer_identity=""
if [[ -n "$INSTALLER_CERTIFICATE_P12" ]]; then
    import_p12 "$INSTALLER_CERTIFICATE_P12" /usr/bin/productbuild /usr/bin/productsign /usr/bin/pkgbuild
    # By name: productbuild finds identities by name.
    installer_identity="$(identity "Developer ID Installer" basic | cut -f2)"
    if [[ -z "$installer_identity" ]]; then
        echo "::error::The installer certificate holds no valid Developer ID Installer identity${TEAM_ID:+ for team $TEAM_ID}."
        exit 1
    fi
    installer_signing=developer-id
fi

notarization=no
key_path=""
if [[ -n "$NOTARY_KEY_ID" && -n "$NOTARY_ISSUER_ID" && -n "$NOTARY_KEY_P8" ]]; then
    key_path="$work/AuthKey_$NOTARY_KEY_ID.p8"
    (umask 077 && base64 --decode <<<"$NOTARY_KEY_P8" >"$key_path")
    if [[ "$signing" != none || "$installer_signing" != none ]]; then
        notarization=yes
    fi
fi

missing=()
IFS=, read -r -a required <<<"${REQUIRE// /}"
for need in ${required[@]+"${required[@]}"}; do
    case "$need" in
        application) [[ "$signing" != none ]] || missing+=("the Developer ID Application certificate") ;;
        installer) [[ "$installer_signing" != none ]] || missing+=("the Developer ID Installer certificate") ;;
        notarization) [[ "$notarization" == yes ]] || missing+=("the App Store Connect API key") ;;
        "") ;;
        *) echo "::error::require holds '$need'; use application, installer, or notarization."; exit 1 ;;
    esac
done
if ((${#missing[@]} > 0)); then
    for item in "${missing[@]}"; do echo "::error::Signing needs $item, and its secrets aren't set."; done
    exit 1
fi

output keychain "$keychain"
output sign-identity "$sign_identity"
output installer-identity "$installer_identity"
output notary-key-path "$key_path"
output signing "$signing"
output installer-signing "$installer_signing"
output notarization "$notarization"
echo "Application signing: $signing. Installer signing: $installer_signing. Notarization: $notarization."
