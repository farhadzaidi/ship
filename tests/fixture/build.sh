#!/bin/bash
# The build command of ship's own release dry run, standing in for a project's: checks the
# tools the matrix entry asked for and the version ship set, compiles the fixture, and leaves
# the program where the entry's packaging fields look for it: dist/bin/ship-fixture, and on
# macOS a universal dist/Fixture.app. Env: what release.yml gives a build, plus FIXTURE_* from
# the entry's env, and FIXTURE_TARGETS, the Rust targets to build.
set -euo pipefail

check() { echo "+ $*"; "$@"; }
[[ -n "$SHIP_VERSION" && -n "$SHIP_PLATFORM" && -d "$SHIP_OUTPUT_DIR" ]] || { echo "SHIP_* isn't set"; exit 1; }
[[ "$FIXTURE_PLATFORM" == "platform $SHIP_PLATFORM" ]] || { echo "env wasn't expanded: '$FIXTURE_PLATFORM'"; exit 1; }
# The version files hold the version being released, in this checkout only.
grep -qx "version = \"$SHIP_VERSION\"" tests/fixture/crate/Cargo.toml || { echo "Cargo.toml doesn't hold $SHIP_VERSION"; exit 1; }
grep -qx "version $SHIP_VERSION" tests/fixture/version.txt || { echo "version.txt doesn't hold $SHIP_VERSION"; exit 1; }

check wasm-bindgen --version
check node --version
check pnpm -C tests/fixture/ui build
mkdir -p dist/bin
for target in $FIXTURE_TARGETS; do
    check cargo build --release --locked --manifest-path tests/fixture/crate/Cargo.toml --target "$target"
done
binaries=()
for target in $FIXTURE_TARGETS; do
    binaries+=("tests/fixture/crate/target/$target/release/ship-fixture")
done
if [[ "$RUNNER_OS" == macOS ]]; then
    check lipo -create -output dist/bin/ship-fixture "${binaries[@]}"
    app=dist/Fixture.app
    mkdir -p "$app/Contents/MacOS"
    cp tests/fixture/macos/Info.plist "$app/Contents/Info.plist"
    cp dist/bin/ship-fixture "$app/Contents/MacOS/ship-fixture"
    grep -q "<string>$SHIP_VERSION</string>" "$app/Contents/Info.plist" || { echo "Info.plist doesn't hold $SHIP_VERSION"; exit 1; }
    # No signing secrets in CI, so these are set and empty.
    [[ "${FIXTURE_SIGN_IDENTITY-unset}" == "" && "${SHIP_SIGN_IDENTITY-unset}" == "" ]] ||
        { echo "the signing variables aren't set"; exit 1; }
else
    cp "${binaries[0]}" dist/bin/ship-fixture
fi
[[ "$(dist/bin/ship-fixture)" == "ship-fixture $SHIP_VERSION" ]] || { echo "the program doesn't say $SHIP_VERSION"; exit 1; }
