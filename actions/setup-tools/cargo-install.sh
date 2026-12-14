#!/bin/bash
# Installs each cargo tool (name or name@version) with cargo install --locked. The fallback when
# no working prebuilt binary was found: one that downloaded but doesn't run here (such as one
# linked against a newer glibc than the runner's) is still in ~/.cargo/bin, so --force
# replaces it.
# Env: CARGO_TOOLS (space-separated).
set -euo pipefail

for tool in $CARGO_TOOLS; do
    cargo install --locked --force "$tool"
done
