#!/bin/bash
# Checks $DIRECTORY against the newline-separated $EXPECTED names or shell patterns.
# Env: DIRECTORY, EXPECTED, VERSION, STRICT. Runs locally too:
#   DIRECTORY=dist EXPECTED=$'app-{version}.tar.gz\ninstall.sh' VERSION=1.0.0 STRICT=true check-files.sh
set -euo pipefail
shopt -s nullglob

[[ -d "$DIRECTORY" ]] || { echo "::error::There's no folder $DIRECTORY."; exit 1; }
cd "$DIRECTORY"

patterns=()
while IFS= read -r line; do
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    patterns+=("${line//\{version\}/$VERSION}")
done <<<"$EXPECTED"
((${#patterns[@]} > 0)) || { echo "::error::No expected files were given."; exit 1; }

failed=0
for pattern in "${patterns[@]}"; do
    # Unquoted on purpose: a pattern may hold * or ?.
    # shellcheck disable=SC2206
    # An empty IFS (kept from here on) leaves names with spaces whole; only globbing applies.
    IFS= matches=($pattern)
    # A name without * or ? stays as it is, found or not.
    if ((${#matches[@]} == 0)) || [[ ! -e "${matches[0]}" ]]; then
        echo "::error::Missing: $pattern"
        failed=1
    fi
done

if [[ "$STRICT" == true ]]; then
    for file in *; do
        matched=0
        for pattern in "${patterns[@]}"; do
            # shellcheck disable=SC2053
            [[ "$file" == $pattern ]] && { matched=1; break; }
        done
        ((matched)) || { echo "::error::Not expected: $file"; failed=1; }
    done
fi

((failed == 0)) || exit 1
echo "Every expected file is here:"
ls -l
