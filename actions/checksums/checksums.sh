#!/bin/bash
# Writes "<sha256>  <name>" for every file in $DIRECTORY, sorted by name, to $DIRECTORY/$OUTPUT.
# The format is what `sha256sum --check` and `shasum -a 256 --check` read.
set -euo pipefail
shopt -s nullglob

cd "$DIRECTORY"
files=()
for file in *; do
    [[ -f "$file" && "$file" != "$OUTPUT" ]] && files+=("$file")
done
((${#files[@]} > 0)) || { echo "::error::$DIRECTORY holds no files to checksum."; exit 1; }

if command -v sha256sum >/dev/null; then
    sha256sum -- "${files[@]}" >"$OUTPUT"
else
    shasum -a 256 -- "${files[@]}" >"$OUTPUT"
fi
cat "$OUTPUT"
echo "path=$PWD/$OUTPUT" >>"${GITHUB_OUTPUT:-/dev/null}"
