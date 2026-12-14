#!/bin/bash
# Packs files into a .tar.gz or .zip, under one top folder named like the archive unless
# TOP is false: the release archive of a command-line tool.
# Env: OUTPUT (the file name, ending in .tar.gz, .tgz, or .zip; may hold {version} and
# {platform}), OUTPUT_DIR, VERSION, PLATFORM, FILES (one per line: a path, or path=>name to
# rename it in the archive; folders are copied whole), TOP.
set -euo pipefail

fail() { echo "::error::$*"; exit 1; }
[[ -n "${OUTPUT:-}" ]] || fail "No archive name was given."
name="${OUTPUT//\{version\}/${VERSION:-}}"
name="${name//\{platform\}/${PLATFORM:-}}"
case "$name" in
    *.tar.gz) stem="${name%.tar.gz}" format=tar ;;
    *.tgz) stem="${name%.tgz}" format=tar ;;
    *.zip) stem="${name%.zip}" format=zip ;;
    *) fail "The archive's name must end in .tar.gz, .tgz, or .zip: $name" ;;
esac
mkdir -p "$OUTPUT_DIR"
out="$(cd "$OUTPUT_DIR" && pwd)/$name"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
stage="$work/stage"
dest="$stage" entries=.
[[ "${TOP:-true}" == false ]] || dest="$stage/$stem" entries="$stem"
mkdir -p "$dest"

count=0
while IFS= read -r line; do
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    source="${line%%=>*}"
    target="$(basename "$source")"
    [[ "$line" == *"=>"* ]] && target="${line#*=>}"
    source="${source%"${source##*[![:space:]]}"}"
    target="${target#"${target%%[![:space:]]*}"}"
    [[ -e "$source" ]] || fail "There's no $source."
    mkdir -p "$(dirname "$dest/$target")"
    cp -R "$source" "$dest/$target"
    count=$((count + 1))
done <<<"${FILES:-}"
((count > 0)) || fail "No files were given."

rm -f "$out"
if [[ "$format" == zip ]]; then
    if command -v zip >/dev/null; then
        (cd "$stage" && zip -qr -X "$out" .)
    else
        # Git Bash on Windows: PowerShell needs Windows paths.
        native_stage="$stage" native_out="$out"
        if command -v cygpath >/dev/null; then
            native_stage="$(cygpath -w "$stage")" native_out="$(cygpath -w "$out")"
        fi
        pwsh -NoProfile -Command "Compress-Archive -Path (Join-Path '$native_stage' '*') -DestinationPath '$native_out'"
    fi
elif [[ "$(tar --version 2>/dev/null)" == *GNU* ]]; then
    tar --create --gzip --file "$out" --directory "$stage" --sort=name --owner=0 --group=0 --numeric-owner "$entries"
else
    tar -czf "$out" -C "$stage" --uid 0 --gid 0 "$entries"
fi
{
    echo "path=$out"
    echo "name=$name"
} >>"${GITHUB_OUTPUT:-/dev/null}"
echo "Built $name:"
if [[ "$format" == zip ]]; then (cd "$stage" && find . -type f | sort); else tar -tzf "$out"; fi
