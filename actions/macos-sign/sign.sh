#!/bin/bash
# Signs a macOS app bundle inside out: every nested Mach-O file and bundle first, deepest
# first, then the app. With the hardened runtime, and a secure timestamp when signing with
# a real identity, as notarization needs. Without an identity it signs ad hoc.
# Optionally checks every Mach-O file holds the given architectures.
#
# Env: APP, IDENTITY (empty or - for ad hoc), KEYCHAIN, ENTITLEMENTS, NESTED_ENTITLEMENTS,
# HARDENED_RUNTIME (true), TIMESTAMP (auto, true, false), ARCHITECTURES. Runs locally too:
#   APP=dist/My.app IDENTITY="Developer ID Application: …" sign.sh
set -euo pipefail

fail() { echo "::error::$*"; exit 1; }
[[ "$(uname -s)" == Darwin ]] || fail "Signing an app runs on macOS only."
[[ -d "${APP:-}" && "$APP" == *.app ]] || fail "There's no app bundle at '${APP:-}'."
APP="$(cd "$(dirname "$APP")" && pwd)/$(basename "$APP")"
IDENTITY="${IDENTITY:-}"
[[ -n "$IDENTITY" ]] || IDENTITY=-
for file in "${ENTITLEMENTS:-}" "${NESTED_ENTITLEMENTS:-}"; do
    [[ -z "$file" || -f "$file" ]] || fail "There's no entitlements file at $file."
done

options=(--force --sign "$IDENTITY")
[[ "${HARDENED_RUNTIME:-true}" == false ]] || options+=(--options runtime)
case "${TIMESTAMP:-auto}" in
    true) options+=(--timestamp) ;;
    false) options+=(--timestamp=none) ;;
    *) [[ "$IDENTITY" == - ]] && options+=(--timestamp=none) || options+=(--timestamp) ;;
esac
[[ -z "${KEYCHAIN:-}" ]] || options+=(--keychain "$KEYCHAIN")

is_macho() { [[ "$(file -b "$1")" == Mach-O* ]]; }
depth() { awk -F/ '{ print NF "\t" $0 }'; }

main_executable="$APP/Contents/MacOS/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Contents/Info.plist" 2>/dev/null || true)"

# Nested bundles and Mach-O files besides the app's main executable, deepest first, so each
# container is signed after what it holds.
nested=()
while IFS= read -r path; do
    nested+=("$path")
done < <(
    find "$APP/Contents" -mindepth 1 \( -type d \( -name '*.app' -o -name '*.framework' -o -name '*.appex' \
        -o -name '*.xpc' -o -name '*.bundle' -o -name '*.plugin' -o -name '*.qlgenerator' \) -print \) \
        -o \( -type f -perm -u+x -print \) -o \( -type f \( -name '*.dylib' -o -name '*.so' \) -print \) |
        while IFS= read -r path; do
            if [[ -f "$path" ]]; then
                [[ "$path" == "$main_executable" ]] && continue
                is_macho "$path" || continue
            fi
            echo "$path"
        done | depth | sort -t$'\t' -k1,1nr -k2 | cut -f2-
)

for path in ${nested[@]+"${nested[@]}"}; do
    extra=()
    [[ -n "${NESTED_ENTITLEMENTS:-}" && ("$path" == *.app || -f "$path") ]] && extra=(--entitlements "$NESTED_ENTITLEMENTS")
    echo "Signing ${path#"$APP/"}"
    codesign "${options[@]}" ${extra[@]+"${extra[@]}"} "$path"
done
extra=()
[[ -z "${ENTITLEMENTS:-}" ]] || extra=(--entitlements "$ENTITLEMENTS")
echo "Signing $(basename "$APP")"
codesign "${options[@]}" ${extra[@]+"${extra[@]}"} "$APP"
codesign --verify --strict --deep --verbose=2 "$APP"

# Every Mach-O file's architectures, checked one by one: newer lipo refuses -verify_arch
# with more than one.
archs="$(lipo -archs "$main_executable" 2>/dev/null || true)"
if [[ -n "${ARCHITECTURES:-}" ]]; then
    while IFS= read -r -d '' path; do
        is_macho "$path" || continue
        for arch in ${ARCHITECTURES//,/ }; do
            lipo "$path" -verify_arch "$arch" || fail "${path#"$APP/"} has no $arch code."
        done
    done < <(find "$APP" -type f -print0)
    echo "Every Mach-O file holds $ARCHITECTURES."
fi

if [[ " $archs " == *" arm64 "* && " $archs " == *" x86_64 "* ]]; then
    arch=universal
else
    arch="$(xargs <<<"$archs")"
fi
signing=developer-id
[[ "$IDENTITY" == - ]] && signing=ad-hoc
{
    echo "app=$APP"
    echo "arch=${arch:-unknown}"
    echo "signing=$signing"
} >>"${GITHUB_OUTPUT:-/dev/null}"
echo "Signed $(basename "$APP") ($signing, ${arch:-unknown})."
