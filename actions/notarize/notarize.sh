#!/bin/bash
# Notarizes each file in $FILES, then staples and validates it.
# Env: FILES, KEY_PATH, KEY_ID, ISSUER_ID, STAPLE, TIMEOUT.
set -euo pipefail
shopt -s nullglob

[[ -f "$KEY_PATH" ]] || { echo "::error::There's no API key at the key path."; exit 1; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
auth=(--key "$KEY_PATH" --key-id "$KEY_ID" --issuer "$ISSUER_ID")

# A string field of notarytool's one-line JSON output.
json_field() {
    sed -n "s/.*\"$1\" *: *\"\([^\"]*\)\".*/\1/p" "$2"
}

notarize() {
    local file="$1" submit="$1" result="$work/result.json" status id
    if [[ "$file" == *.app ]]; then
        submit="$work/$(basename "$file").zip"
        ditto -c -k --keepParent "$file" "$submit"
    fi
    echo "Notarizing $(basename "$file")…"
    xcrun notarytool submit "$submit" "${auth[@]}" --wait --timeout "$TIMEOUT" --output-format json >"$result" || true
    status="$(json_field status "$result")"
    if [[ "$status" != Accepted ]]; then
        cat "$result" >&2
        id="$(json_field id "$result")"
        [[ -z "$id" ]] || xcrun notarytool log "$id" "${auth[@]}" >&2 || true
        echo "::error::Notarization of $(basename "$file") ended as ${status:-unknown}."
        exit 1
    fi
    if [[ "$STAPLE" == true && "$file" != *.zip ]]; then
        xcrun stapler staple "$file"
        xcrun stapler validate "$file"
    fi
    case "$file" in
        *.app) spctl --assess --type execute --verbose "$file" ;;
        *.dmg) spctl --assess --type open --context context:primary-signature --verbose "$file" ;;
        *.pkg) spctl --assess --type install --verbose "$file" ;;
    esac
}

count=0
while IFS= read -r pattern; do
    [[ -n "${pattern// /}" ]] || continue
    # shellcheck disable=SC2206 # patterns are expanded on purpose
    # An empty IFS (kept from here on) leaves names with spaces whole; only globbing applies.
    IFS= matches=($pattern)
    ((${#matches[@]} > 0)) && [[ -e "${matches[0]}" ]] || { echo "::error::Nothing matches $pattern."; exit 1; }
    for file in "${matches[@]}"; do
        notarize "$file"
        count=$((count + 1))
    done
done <<<"$FILES"
((count > 0)) || { echo "::error::No files to notarize were given."; exit 1; }
echo "Notarized $count file(s)."
