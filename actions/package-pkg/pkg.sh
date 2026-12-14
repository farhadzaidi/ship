#!/bin/bash
# Builds an installer package that puts an app in a fixed folder (/Applications by default):
# pkgbuild makes the app's component package, and productbuild wraps it in a product
# archive, from the project's Distribution.xml and resources or from one made from inputs,
# signed when given an installer identity.
#
# Env: APP, OUTPUT, OUTPUT_DIR, VERSION, IDENTIFIER, INSTALL_LOCATION, COMPONENT_PLIST,
# SCRIPTS, RESOURCES, DISTRIBUTION, TITLE, MIN_OS, BACKGROUND, BACKGROUND_DARK, WELCOME,
# CONCLUSION, LICENSE, HOST_ARCHITECTURES, RELOCATABLE, IDENTITY, KEYCHAIN.
# OUTPUT may hold {app}, {version}, and {arch}.
set -euo pipefail

fail() { echo "::error::$*"; exit 1; }
[[ "$(uname -s)" == Darwin ]] || fail "Installer packages are built on macOS only."
[[ -d "${APP:-}" && "$APP" == *.app ]] || fail "There's no app bundle at '${APP:-}'."
[[ -n "${VERSION:-}" ]] || fail "No version was given (version, or SHIP_VERSION)."
[[ -n "${IDENTIFIER:-}" ]] || fail "The package needs an identifier, such as com.example.app.pkg; its receipt is named by it."
APP="$(cd "$(dirname "$APP")" && pwd)/$(basename "$APP")"
app_name="$(basename "$APP" .app)"
plist="$APP/Contents/Info.plist"
for file in "${COMPONENT_PLIST:-}" "${DISTRIBUTION:-}" "${BACKGROUND:-}" "${BACKGROUND_DARK:-}" \
    "${WELCOME:-}" "${CONCLUSION:-}" "${LICENSE:-}"; do
    [[ -z "$file" || -f "$file" ]] || fail "There's no $file."
done
for folder in "${SCRIPTS:-}" "${RESOURCES:-}"; do
    [[ -z "$folder" || -d "$folder" ]] || fail "There's no folder $folder."
done

executable="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$plist" 2>/dev/null || true)"
archs=" $(lipo -archs "$APP/Contents/MacOS/$executable" 2>/dev/null || true) "
if [[ "$archs" == *" arm64 "* && "$archs" == *" x86_64 "* ]]; then arch=universal; else arch="$(xargs <<<"$archs")"; fi
host_architectures="${HOST_ARCHITECTURES:-}"
if [[ -z "$host_architectures" ]]; then
    if [[ "$arch" == universal ]]; then
        host_architectures=arm64,x86_64
    else
        host_architectures="$(xargs <<<"$archs" | tr ' ' ',')"
    fi
fi
min_os="${MIN_OS:-}"
[[ -n "$min_os" ]] || min_os="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$plist" 2>/dev/null || true)"
title="${TITLE:-$app_name}"
location="${INSTALL_LOCATION:-/Applications}"

name="${OUTPUT:-}"
[[ -n "$name" ]] || name="{app}-{version}-macos-{arch}.pkg"
name="${name//\{app\}/$app_name}"
name="${name//\{version\}/$VERSION}"
name="${name//\{arch\}/${arch:-unknown}}"
[[ "$name" == *.pkg ]] || name="$name.pkg"
mkdir -p "$OUTPUT_DIR"
pkg="$(cd "$OUTPUT_DIR" && pwd)/$name"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
root="$work/root"
components="$work/components"
mkdir -p "$root" "$components"
ditto "$APP" "$root/$app_name.app"

# The component list: the project's, or pkgbuild's own analysis made not relocatable, so
# the app always lands in the install location rather than over a copy macOS saw elsewhere,
# and not version-checked, so installing an older version goes back to it.
component_plist="${COMPONENT_PLIST:-}"
if [[ -z "$component_plist" ]]; then
    component_plist="$work/component.plist"
    pkgbuild --analyze --root "$root" "$component_plist" >/dev/null
    set_bool() {
        /usr/libexec/PlistBuddy -c "Delete :$1:$2" "$component_plist" >/dev/null 2>&1 || true
        /usr/libexec/PlistBuddy -c "Add :$1:$2 bool $3" "$component_plist"
    }
    for ((i = 0; ; i++)); do
        /usr/libexec/PlistBuddy -c "Print :$i" "$component_plist" >/dev/null 2>&1 || break
        [[ "${RELOCATABLE:-false}" == true ]] || set_bool "$i" BundleIsRelocatable false
        set_bool "$i" BundleIsVersionChecked false
    done
fi

component="$app_name.pkg"
build=(--root "$root" --component-plist "$component_plist" --install-location "$location"
    --identifier "$IDENTIFIER" --version "$VERSION")
[[ -z "${SCRIPTS:-}" ]] || build+=(--scripts "$SCRIPTS")
pkgbuild "${build[@]}" "$components/$component"

# XML-escaped text.
xml() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g' <<<"$1"; }

resources="${RESOURCES:-}"
distribution="$work/Distribution.xml"
if [[ -n "${DISTRIBUTION:-}" ]]; then
    # The project's own, with its placeholders filled.
    PACKAGE_ID="$IDENTIFIER" VERSION="$VERSION" MINIMUM_SYSTEM_VERSION="$min_os" \
        HOST_ARCHITECTURES="$host_architectures" COMPONENT="$component" TITLE="$title" \
        INSTALL_LOCATION="$location" bash "$(dirname "$0")/fill-distribution.sh" "$DISTRIBUTION" "$distribution"
else
    # One made from the inputs: no choices, the root volume only, and light branding.
    generated="$work/resources"
    mkdir -p "$generated"
    [[ -z "$resources" ]] || cp -R "$resources/." "$generated/"
    resources="$generated"
    page() {
        local element="$1" file="$2" type=""
        [[ -n "$file" ]] || return 0
        cp "$file" "$generated/"
        case "$file" in
            *.html | *.htm) type=' mime-type="text/html"' ;;
            *.txt) type=' mime-type="text/plain"' ;;
            *.rtf) type=' mime-type="text/rtf"' ;;
        esac
        echo "    <$element file=\"$(xml "$(basename "$file")")\"$type/>"
    }
    background() {
        local element="$1" file="$2"
        [[ -n "$file" ]] || return 0
        cp "$file" "$generated/"
        echo "    <$element file=\"$(xml "$(basename "$file")")\" alignment=\"bottomleft\" scaling=\"none\"/>"
    }
    {
        echo '<?xml version="1.0" encoding="utf-8"?>'
        echo '<installer-gui-script minSpecVersion="2">'
        echo "    <title>$(xml "$title")</title>"
        background background "${BACKGROUND:-}"
        background background-darkAqua "${BACKGROUND_DARK:-}"
        page welcome "${WELCOME:-}"
        page license "${LICENSE:-}"
        page conclusion "${CONCLUSION:-}"
        # rootVolumeOnly, though deprecated, is what keeps Installer from offering "Change
        # Install Location": a domains element always offers it.
        echo "    <options customize=\"never\" require-scripts=\"false\" rootVolumeOnly=\"true\"${host_architectures:+ hostArchitectures=\"$(xml "$host_architectures")\"}/>"
        if [[ -n "$min_os" ]]; then
            echo '    <volume-check>'
            echo '        <allowed-os-versions>'
            echo "            <os-version min=\"$(xml "$min_os")\"/>"
            echo '        </allowed-os-versions>'
            echo '    </volume-check>'
        fi
        echo '    <choices-outline>'
        echo '        <line choice="default">'
        echo "            <line choice=\"$(xml "$IDENTIFIER")\"/>"
        echo '        </line>'
        echo '    </choices-outline>'
        echo '    <choice id="default"/>'
        echo "    <choice id=\"$(xml "$IDENTIFIER")\" visible=\"false\">"
        echo "        <pkg-ref id=\"$(xml "$IDENTIFIER")\"/>"
        echo '    </choice>'
        echo "    <pkg-ref id=\"$(xml "$IDENTIFIER")\" version=\"$(xml "$VERSION")\" onConclusion=\"none\">$(xml "$component")</pkg-ref>"
        echo '</installer-gui-script>'
    } >"$distribution"
fi
echo "Distribution:"
cat "$distribution"

product=(--distribution "$distribution" --package-path "$components")
[[ -z "$resources" ]] || product+=(--resources "$resources")
signing=unsigned
if [[ -n "${IDENTITY:-}" ]]; then
    product+=(--sign "$IDENTITY" --timestamp)
    [[ -z "${KEYCHAIN:-}" ]] || product+=(--keychain "$KEYCHAIN")
    signing=developer-id
fi
rm -f "$pkg"
productbuild "${product[@]}" "$pkg"
[[ "$signing" == unsigned ]] || pkgutil --check-signature "$pkg"

{
    echo "path=$pkg"
    echo "name=$name"
    echo "signing=$signing"
} >>"${GITHUB_OUTPUT:-/dev/null}"
echo "Built $name ($signing)."
