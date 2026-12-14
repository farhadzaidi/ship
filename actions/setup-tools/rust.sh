#!/bin/bash
# Installs a Rust toolchain with rustup, with extra targets and components, and makes it the
# default. RUST=file installs the toolchain the repository's rust-toolchain.toml names.
# Env: RUST, RUST_TARGETS, RUST_COMPONENTS (space-separated).
set -euo pipefail

rustup set profile minimal
if [[ "$RUST" == file ]]; then
    rustup toolchain install --no-self-update
    toolchain="$(rustup show active-toolchain | cut -d' ' -f1)"
else
    rustup toolchain install "$RUST" --no-self-update
    rustup default "$RUST"
    toolchain="$RUST"
fi
# shellcheck disable=SC2086 # space-separated lists
[[ -z "$RUST_TARGETS" ]] || rustup target add --toolchain "$toolchain" $RUST_TARGETS
# shellcheck disable=SC2086
[[ -z "$RUST_COMPONENTS" ]] || rustup component add --toolchain "$toolchain" $RUST_COMPONENTS
echo "CARGO_TERM_COLOR=always" >>"$GITHUB_ENV"
rustc --version
cargo --version
