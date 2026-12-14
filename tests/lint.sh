#!/bin/bash
# ship's lint: actionlint on the workflows (the templates without shellcheck, since their
# {{PLACEHOLDER}} commands aren't shell yet), shellcheck on the scripts, and the templates'
# placeholders. Downloads a pinned, checksum-verified actionlint into TOOLS_DIR (default
# .ship-local/bin, or the runner's temp folder in CI) unless one of that version is on PATH.
# Run from anywhere: tests/lint.sh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

ACTIONLINT_VERSION=1.7.12
fail() { echo "error: $*" >&2; exit 1; }

actionlint_sum() {
    case "$1" in
        linux_amd64) echo 8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8 ;;
        linux_arm64) echo 325e971b6ba9bfa504672e29be93c24981eeb1c07576d730e9f7c8805afff0c6 ;;
        darwin_amd64) echo 5b44c3bc2255115c9b69e30efc0fecdf498fdb63c5d58e17084fd5f16324c644 ;;
        darwin_arm64) echo aba9ced2dee8d27fecca3dc7feb1a7f9a52caefa1eb46f3271ea66b6e0e6953f ;;
        *) return 1 ;;
    esac
}

sha256() {
    if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1
}

find_actionlint() {
    if command -v actionlint >/dev/null && [[ "$(actionlint -version | head -n 1)" == "$ACTIONLINT_VERSION" ]]; then
        command -v actionlint
        return
    fi
    local dir="${TOOLS_DIR:-${RUNNER_TEMP:-$root/.ship-local}/bin}"
    local binary="$dir/actionlint-$ACTIONLINT_VERSION"
    if [[ ! -x "$binary" ]]; then
        local os arch platform sum archive
        os="$(uname -s | tr '[:upper:]' '[:lower:]')"
        case "$(uname -m)" in
            x86_64 | amd64) arch=amd64 ;;
            aarch64 | arm64) arch=arm64 ;;
            *) fail "No actionlint download for $(uname -m); put actionlint $ACTIONLINT_VERSION on PATH." ;;
        esac
        platform="${os}_$arch"
        sum="$(actionlint_sum "$platform")" || fail "No actionlint download for $platform; put actionlint $ACTIONLINT_VERSION on PATH."
        mkdir -p "$dir"
        archive="$dir/actionlint-$ACTIONLINT_VERSION-$platform.tar.gz"
        curl -fsSL --retry 3 -o "$archive" \
            "https://github.com/rhysd/actionlint/releases/download/v$ACTIONLINT_VERSION/actionlint_${ACTIONLINT_VERSION}_$platform.tar.gz"
        [[ "$(sha256 "$archive")" == "$sum" ]] || { rm -f "$archive"; fail "actionlint's download doesn't match its checksum."; }
        tar -xzf "$archive" -C "$dir" actionlint
        mv "$dir/actionlint" "$binary"
        rm -f "$archive"
    fi
    echo "$binary"
}

actionlint="$(find_actionlint)"
echo "actionlint $("$actionlint" -version | head -n 1)"
"$actionlint" .github/workflows/*.yml
"$actionlint" -shellcheck= templates/workflows/*.yml

echo "shellcheck $(shellcheck --version | sed -n 's/^version: //p')"
shellcheck -S warning actions/*/*.sh tests/*.sh tests/fixture/*.sh templates/uninstall/uninstall.sh \
    tests/fixture/macos/installer/scripts/*
shellcheck -S warning --shell=sh templates/install/install.sh

# Placeholders: {{NAME}} in upper case, which `grep -rnE '\{\{[A-Z0-9_]+\}\}'` finds in a
# project after adopting a template, and which GitHub's ${{ expressions }} never match.
problems=0
# Lower-case or spaced braces would slip past that search. {{...}} is prose about placeholders.
# Handlebars templates (.hbs) are used as they are, with braces of their own.
if grep -rnIE --exclude='*.hbs' '\{\{' templates | sed -E 's/\$\{\{[^}]*\}\}//g; s/\{\{([A-Z0-9_]+|\.\.\.)\}\}//g' | grep -F '{{'; then
    echo "error: the lines above hold {{ that isn't a {{NAME}} placeholder" >&2
    problems=1
fi
# Every reference to ship from a template is a placeholder, pinned to a commit.
if grep -rnE 'uses: *"?[^"{ ]+/ship/' templates; then
    echo "error: templates refer to ship as {{SHIP_REPO}}@{{SHIP_SHA}}, not by name" >&2
    problems=1
fi
# Every action from another repository is pinned to a full commit SHA, with its version as a
# comment; ship's own (./ and {{SHIP_REPO}}) and the README's <commit SHA> are the exceptions.
if grep -rnE '^\s*(- )?uses:' .github actions templates skill README.md |
    grep -vE 'uses: *"?(\./|\{\{SHIP_REPO\}\})' | grep -vE 'uses: *[^ ]+@([0-9a-f]{40}|<commit SHA>) # v[0-9]'; then
    echo "error: pin the actions above to a full commit SHA with a # vX.Y.Z comment" >&2
    problems=1
fi
((problems == 0)) || exit 1
echo "Lint passed."
