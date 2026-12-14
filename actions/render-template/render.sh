#!/bin/bash
# Fills $TEMPLATE into $OUTPUT. Env: TEMPLATE, OUTPUT, VERSION, and optionally SUMS, CHECKSUMS, VALUES.
# Runs locally too:
#   TEMPLATE=cask.rb.template OUTPUT=out/app.rb VERSION=1.2.3 SUMS=SHA256SUMS \
#     CHECKSUMS='SHA256_DMG=App-{version}-macos-universal.dmg' render.sh
set -euo pipefail

[[ -f "$TEMPLATE" ]] || { echo "::error::There's no template at $TEMPLATE."; exit 1; }

# The SHA-256 SHA256SUMS lists for $1. Lines are "<hash>  <name>" or "<hash> *<name>".
sum_of() {
    local hash
    hash="$(awk -v name="$1" '{ file = $2; sub(/^\*/, "", file); if (file == name) { print tolower($1); exit } }' "$SUMS")"
    if [[ ! "$hash" =~ ^[0-9a-f]{64}$ ]]; then
        echo "::error::SHA256SUMS lists no SHA-256 for $1." >&2
        return 1
    fi
    echo "$hash"
}

# Replaces every @$1@ in the text on stdin with $2, literally.
replace() {
    NAME="@$1@" VALUE="$2" awk '{
        out = ""; line = $0; name = ENVIRON["NAME"]; value = ENVIRON["VALUE"]
        while ((i = index(line, name)) > 0) { out = out substr(line, 1, i - 1) value; line = substr(line, i + length(name)) }
        print out line
    }'
}

text="$(replace VERSION "$VERSION" <"$TEMPLATE")"

while IFS= read -r line; do
    [[ -n "${line// /}" ]] || continue
    name="${line%%=*}"
    file="${line#*=}"
    file="${file//\{version\}/$VERSION}"
    [[ -f "${SUMS:-}" ]] || { echo "::error::checksums needs sums, the path of SHA256SUMS."; exit 1; }
    hash="$(sum_of "$file")"
    text="$(replace "$name" "$hash" <<<"$text")"
done <<<"${CHECKSUMS:-}"

while IFS= read -r line; do
    [[ -n "${line// /}" ]] || continue
    text="$(replace "${line%%=*}" "${line#*=}" <<<"$text")"
done <<<"${VALUES:-}"

if left="$(grep -n '@[A-Z0-9_]\{2,\}@' <<<"$text")"; then
    echo "$left" >&2
    echo "::error::$TEMPLATE has placeholders nothing filled. Add them to checksums or values."
    exit 1
fi

mkdir -p "$(dirname "$OUTPUT")"
printf '%s\n' "$text" >"$OUTPUT"
echo "Rendered $OUTPUT:"
cat "$OUTPUT"
