#!/bin/bash
# Turns setup-tools' inputs into what each of its steps does, as step outputs. Lists may be
# separated by spaces, commas, or newlines. A value of false turns a tool off.
# Env: RUST, RUST_TARGETS, RUST_COMPONENTS, CARGO_TOOLS, NODE, PNPM, NODE_DIR, NODE_INSTALL,
# PYTHON, PIP_PACKAGES, DOTNET, WIX, WIX_EXTENSIONS, NSIS, APT_PACKAGES, BREW_PACKAGES,
# CHOCO_PACKAGES.
set -euo pipefail

# A list input as one space-separated line.
list() { tr ',\n\r\t' '    ' <<<"${1:-}" | xargs; }
# An input that may be true (meaning the default), false or empty (off), or a value.
value() {
    case "${1:-}" in
        "" | false) echo "" ;;
        true) echo "$2" ;;
        *) echo "$1" ;;
    esac
}
fail() { echo "::error::$*"; exit 1; }
out() { echo "$1=$2" >>"$GITHUB_OUTPUT"; }

targets="$(list "${RUST_TARGETS:-}")"
components="$(list "${RUST_COMPONENTS:-}")"
cargo_tools="$(list "${CARGO_TOOLS:-}")"
rust="$(value "${RUST:-}" stable)"
# Targets, components, or cargo tools need a toolchain, stable unless rust says otherwise.
if [[ -z "$rust" && "${RUST:-}" != false && -n "$targets$components$cargo_tools" ]]; then
    rust=stable
fi
[[ -n "$rust" || -z "$targets$components$cargo_tools" ]] ||
    fail "rust is false, but rust-targets, rust-components, or cargo-tools need it."
out rust "$rust"
out rust-targets "$targets"
out rust-components "$components"
out cargo-tools "$cargo_tools"
out cargo-tools-csv "${cargo_tools// /,}"

node_dir="${NODE_DIR:-.}"
node_dir="${node_dir%/}"
pnpm="$(value "${PNPM:-}" true)"
pnpm_version="" pnpm_package_json=""
case "$pnpm" in
    "") ;;
    true) pnpm_package_json="$node_dir/package.json" ;;
    *package.json) pnpm_package_json="$pnpm" ;;
    *) pnpm_version="$pnpm" ;;
esac
[[ -z "$pnpm_package_json" || -f "$pnpm_package_json" ]] ||
    fail "pnpm reads its version from $pnpm_package_json, which doesn't exist."
node="$(value "${NODE:-}" "lts/*")"
[[ -z "$node" && -n "$pnpm" ]] && node="lts/*"
out node "$node"
out pnpm "$pnpm"
out pnpm-version "$pnpm_version"
out pnpm-package-json "${pnpm_package_json:-package.json}"

# Dependencies: cached by their lock file, and installed with the matching command unless
# node-install says otherwise.
cache="" lockfile="" install=""
if [[ -n "$node" ]]; then
    if [[ -f "$node_dir/pnpm-lock.yaml" ]]; then
        cache=pnpm lockfile="$node_dir/pnpm-lock.yaml" install="pnpm install --frozen-lockfile"
        [[ -n "$pnpm" ]] || fail "$node_dir has pnpm-lock.yaml; set pnpm too (true reads packageManager from package.json)."
    elif [[ -f "$node_dir/package-lock.json" ]]; then
        cache=npm lockfile="$node_dir/package-lock.json" install="npm ci"
    elif [[ -f "$node_dir/yarn.lock" ]]; then
        cache=yarn lockfile="$node_dir/yarn.lock"
    fi
    case "${NODE_INSTALL:-}" in
        "" | true) ;;
        false) install="" ;;
        *) install="$NODE_INSTALL" ;;
    esac
    [[ "${NODE_INSTALL:-}" != true || -n "$install" ]] ||
        fail "node-install is true, but $node_dir has no pnpm-lock.yaml or package-lock.json; give the command instead."
fi
out node-dir "$node_dir"
out node-cache "$cache"
out node-lockfile "$lockfile"
out node-install "$install"

pip="$(list "${PIP_PACKAGES:-}")"
python="$(value "${PYTHON:-}" 3.x)"
[[ -z "$python" && -n "$pip" ]] && python=3.x
out python "$python"
out pip-packages "$pip"

wix="$(value "${WIX:-}" "")"
[[ "${WIX:-}" != true ]] || fail "wix needs a version, such as 5.0.2."
wix_extensions=""
for extension in $(list "${WIX_EXTENSIONS:-}"); do
    [[ -n "$wix" ]] || fail "wix-extensions needs wix set to a version."
    # Extensions match WiX's own version unless they name one.
    [[ "$extension" == */* ]] || extension="$extension/$wix"
    wix_extensions+="${wix_extensions:+ }$extension"
done
out dotnet "$(value "${DOTNET:-}" 8.0.x)"
out wix "$wix"
out wix-extensions "$wix_extensions"
out nsis "$(value "${NSIS:-}" any)"

out apt-packages "$(list "${APT_PACKAGES:-}")"
out brew-packages "$(list "${BREW_PACKAGES:-}")"
out choco-packages "$(list "${CHOCO_PACKAGES:-}")"
