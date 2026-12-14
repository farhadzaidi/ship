#!/bin/bash
# Builds a disk image holding an app with dmgbuild, from the project's own settings file or
# from ship's (settings.py beside this script), then signs it when given an identity.
#
# Env: APP, OUTPUT, OUTPUT_DIR, VERSION, VOLUME_NAME, SETTINGS, BACKGROUND, ICON,
# WINDOW_SIZE, ICON_SIZE, TEXT_SIZE, APP_POSITION, APPLICATIONS_POSITION, HIDE_EXTENSION,
# FORMAT, FILESYSTEM, DEFINES (NAME=value lines, or a JSON object), IDENTITY, KEYCHAIN,
# DMGBUILD (the dmgbuild command). OUTPUT may hold {app}, {version}, and {arch}.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
fail() { echo "::error::$*"; exit 1; }
[[ "$(uname -s)" == Darwin ]] || fail "Disk images are built on macOS only."
[[ -d "${APP:-}" && "$APP" == *.app ]] || fail "There's no app bundle at '${APP:-}'."
[[ -n "${VERSION:-}" ]] || fail "No version was given (version, or SHIP_VERSION)."
APP="$(cd "$(dirname "$APP")" && pwd)/$(basename "$APP")"
app_name="$(basename "$APP" .app)"
dmgbuild="${DMGBUILD:-dmgbuild}"

# The app's architectures, from its main executable.
executable="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Contents/Info.plist" 2>/dev/null || true)"
archs=" $(lipo -archs "$APP/Contents/MacOS/$executable" 2>/dev/null || true) "
if [[ "$archs" == *" arm64 "* && "$archs" == *" x86_64 "* ]]; then arch=universal; else arch="$(xargs <<<"$archs")"; fi

name="${OUTPUT:-}"
[[ -n "$name" ]] || name="{app}-{version}-macos-{arch}.dmg"
name="${name//\{app\}/$app_name}"
name="${name//\{version\}/$VERSION}"
name="${name//\{arch\}/${arch:-unknown}}"
[[ "$name" == *.dmg ]] || name="$name.dmg"
mkdir -p "$OUTPUT_DIR"
dmg="$(cd "$OUTPUT_DIR" && pwd)/$name"

settings="${SETTINGS:-}"
[[ -n "$settings" ]] || settings="$here/settings.py"
[[ -f "$settings" ]] || fail "There's no dmgbuild settings file at $settings."
for file in "${BACKGROUND:-}" "${ICON:-}"; do
    [[ -z "$file" || -e "$file" ]] || fail "There's no $file."
done

defines=(-D "app=$APP")
add() { [[ -z "$2" ]] || defines+=(-D "$1=$2"); }
add background "${BACKGROUND:-}"
add icon "${ICON:-}"
add window_size "${WINDOW_SIZE:-}"
add icon_size "${ICON_SIZE:-}"
add text_size "${TEXT_SIZE:-}"
add app_position "${APP_POSITION:-}"
add applications_position "${APPLICATIONS_POSITION:-}"
add hide_extension "${HIDE_EXTENSION:-}"
add format "${FORMAT:-}"
add filesystem "${FILESYSTEM:-}"
add version "$VERSION"
# The project's own defines, for its own settings file.
extra="$(python3 - <<'EOF'
import json, os, sys
text = os.environ.get("DEFINES", "").strip()
if text.startswith('"'):
    text = json.loads(text).strip()
if text and text != "null":
    if text.startswith("{"):
        for key, value in json.loads(text).items():
            value = "" if value is None else str(value).lower() if isinstance(value, bool) else str(value)
            print(f"{key}={os.path.expandvars(value)}")
    else:
        for line in text.splitlines():
            if line.strip():
                if "=" not in line:
                    sys.exit(f"defines line '{line}' isn't NAME=value")
                print(os.path.expandvars(line.strip()))
EOF
)" || fail "defines must be NAME=value lines or a JSON object."
while IFS= read -r line; do
    [[ -n "$line" ]] && defines+=(-D "$line")
done <<<"$extra"

rm -f "$dmg"
# hdiutil now and then fails with "Resource busy" on build machines; a retry gets past it.
for attempt in 1 2 3; do
    if "$dmgbuild" -s "$settings" "${defines[@]}" "${VOLUME_NAME:-$app_name}" "$dmg"; then
        break
    fi
    ((attempt < 3)) || fail "dmgbuild couldn't make the disk image."
    echo "dmgbuild failed; trying again."
    sleep 5
done

signing=unsigned
if [[ -n "${IDENTITY:-}" && "$IDENTITY" != - ]]; then
    options=(--force --timestamp --sign "$IDENTITY")
    [[ -z "${KEYCHAIN:-}" ]] || options+=(--keychain "$KEYCHAIN")
    codesign "${options[@]}" "$dmg"
    codesign --verify --verbose=2 "$dmg"
    signing=developer-id
fi

{
    echo "path=$dmg"
    echo "name=$name"
    echo "signing=$signing"
} >>"${GITHUB_OUTPUT:-/dev/null}"
echo "Built $name ($signing)."
