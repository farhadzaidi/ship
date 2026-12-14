#!/bin/bash
# Builds Linux packages for this machine's architecture from one nfpm config: a .deb, an
# .rpm, and a .tar.gz holding the same files as the .deb, under one top folder.
#
# nfpm reads the config with ${NAME} expanded from the environment; this sets VERSION (the
# version), ARCH (nfpm's name for the architecture: amd64, arm64), and MACHINE (x86_64,
# aarch64) for it, plus the given env.
#
# Env: CONFIG, FORMATS, OUTPUT_DIR, VERSION, DEB_NAME, RPM_NAME, TARBALL_NAME, ENV
# (NAME=value lines or a JSON object), NFPM. Names may hold {name}, {version}, {pkgversion},
# {arch} (nfpm's), {machine}, {debarch}, and {rpmarch}.
set -euo pipefail

fail() { echo "::error::$*"; exit 1; }
[[ -f "${CONFIG:-}" ]] || fail "There's no nfpm config at '${CONFIG:-}'."
[[ -n "${VERSION:-}" ]] || fail "No version was given (version, or SHIP_VERSION)."
nfpm="${NFPM:-nfpm}"

machine="$(uname -m)"
case "$machine" in
    x86_64 | amd64) machine=x86_64 arch=amd64 debarch=amd64 rpmarch=x86_64 ;;
    aarch64 | arm64) machine=aarch64 arch=arm64 debarch=arm64 rpmarch=aarch64 ;;
    *) fail "No Linux packages for $machine yet." ;;
esac

# The project's env, for its config.
while IFS= read -r line; do
    [[ -n "$line" ]] && export "${line?}"
done < <(python3 - <<'EOF'
import json, os, sys
text = os.environ.get("ENV", "").strip()
if text.startswith('"'):
    text = json.loads(text).strip()
if text and text != "null":
    pairs = json.loads(text).items() if text.startswith("{") else (l.split("=", 1) for l in text.splitlines() if l.strip())
    for key, value in pairs:
        value = "" if value is None else str(value).lower() if isinstance(value, bool) else str(value)
        print(f"{key.strip()}={os.path.expandvars(value)}")
EOF
)
export VERSION ARCH="$arch" MACHINE="$machine"

name="$(sed -n 's/^name:[[:space:]]*["'\'']\{0,1\}\([^"'\'' #]*\).*/\1/p' "$CONFIG" | head -n 1)"
[[ -n "$name" ]] || fail "$CONFIG has no name."

fill() {
    local text="$1"
    text="${text//\{name\}/$name}"
    text="${text//\{version\}/$VERSION}"
    text="${text//\{pkgversion\}/$pkg_version}"
    text="${text//\{arch\}/$arch}"
    text="${text//\{machine\}/$machine}"
    text="${text//\{debarch\}/$debarch}"
    text="${text//\{rpmarch\}/$rpmarch}"
    echo "$text"
}
# Inside the packages, nfpm writes a pre-release's suffix after a ~ (1.2.0~rc.1), which
# sorts before the release. File names keep the version as given, like every other release
# file, so expected-files and install scripts find them by {version}; {pkgversion} is the
# ~ form, for names that should match the packages' own.
# From a variable: bash 3.2 (macOS's) keeps the backslash of an escaped ~ in a replacement.
tilde='~'
pkg_version="${VERSION/-/$tilde}"
default_deb='{name}_{version}_{debarch}.deb'
default_rpm='{name}-{version}-1.{rpmarch}.rpm'
default_tarball='{name}-{version}-linux-{machine}.tar.gz'
deb_name="$(fill "${DEB_NAME:-$default_deb}")"
rpm_name="$(fill "${RPM_NAME:-$default_rpm}")"
tarball_name="$(fill "${TARBALL_NAME:-$default_tarball}")"

mkdir -p "$OUTPUT_DIR"
out="$(cd "$OUTPUT_DIR" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

formats="$(tr ',\n' '  ' <<<"${FORMATS:-deb rpm tar.gz}" | xargs)"
built=()
deb=""
for format in $formats; do
    case "$format" in
        deb)
            deb="$out/$deb_name"
            "$nfpm" package --config "$CONFIG" --packager deb --target "$deb"
            built+=("$deb")
            ;;
        rpm)
            "$nfpm" package --config "$CONFIG" --packager rpm --target "$out/$rpm_name"
            built+=("$out/$rpm_name")
            ;;
        tar.gz) ;;
        *) fail "formats holds '$format'; use deb, rpm, and tar.gz." ;;
    esac
done

if [[ " $formats " == *" tar.gz "* ]]; then
    # The tarball holds exactly the .deb's files, under one top folder named like it.
    if [[ -z "$deb" ]]; then
        deb="$work/package.deb"
        "$nfpm" package --config "$CONFIG" --packager deb --target "$deb" >/dev/null
    fi
    top="${tarball_name%.tar.gz}"
    top="${top%.tgz}"
    mkdir -p "$work/tree/$top"
    if command -v dpkg-deb >/dev/null; then
        dpkg-deb --extract "$deb" "$work/tree/$top"
    else
        (cd "$work" && ar x "$deb" && tar -xpf data.tar.* -C "tree/$top")
    fi
    find "$work/tree/$top" -type d -exec chmod 755 {} +
    if [[ "$(tar --version 2>/dev/null)" == *GNU* ]]; then
        tar --create --gzip --file "$out/$tarball_name" --directory "$work/tree" \
            --sort=name --owner=0 --group=0 --numeric-owner "$top"
    else
        tar -czf "$out/$tarball_name" -C "$work/tree" --uid 0 --gid 0 "$top"
    fi
    built+=("$out/$tarball_name")
fi

((${#built[@]} > 0)) || fail "No formats were given."
{
    echo "files<<SHIP_EOF"
    printf '%s\n' "${built[@]}"
    echo "SHIP_EOF"
} >>"${GITHUB_OUTPUT:-/dev/null}"
echo "Built:"
ls -l "${built[@]}"
