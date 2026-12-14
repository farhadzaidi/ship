#!/bin/bash
# Tests the composite actions' scripts that run anywhere: version, check-files, checksums,
# render-template, package-archive, setup-tools' plan, and, where PowerShell is installed,
# set-env and the Windows packaging helpers.
# Run from anywhere: tests/actions.sh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$work"
failures=0

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }
# expect <name> <0|1> <command...>: the command succeeds (0) or fails (1).
expect() {
    local name="$1" want="$2"
    shift 2
    if "$@" >"$work/log" 2>&1; then got=0; else got=1; fi
    if [[ "$got" == "$want" ]]; then pass "$name"; else fail "$name"; cat "$work/log"; fi
}

export GITHUB_OUTPUT="$work/output"
export PYTHONDONTWRITEBYTECODE=1

# version.py
vp() { python3 "$root/actions/version/version.py" --files "$1" "${@:2}"; }
mkdir -p v/sub
cat >v/Cargo.toml <<'EOF2'
[workspace]
members = ["sub"]

[workspace.package]
version = "1.2.3"
edition = "2021"

[workspace.dependencies]
serde = { version = "1.0.0" }
EOF2
cat >v/Cargo.lock <<'EOF2'
version = 3

[[package]]
name = "app"
version = "1.2.3"

[[package]]
name = "serde"
version = "1.2.3"
source = "registry+https://github.com/rust-lang/crates.io-index"

[[package]]
name = "other"
version = "0.5.0"
EOF2
printf '{\n  "name": "ui",\n  "version": "1.2.3",\n  "dependencies": {"version": "9.9.9"}\n}\n' >v/package.json
printf '{\n  "uuid": "x",\n  "version-name": "1.2.3",\n  "nested": {"deep": {"v": "1.2.3"}}\n}\n' >v/metadata.json
printf '<plist>\n<dict>\n\t<key>CFBundleShortVersionString</key>\n\t<string>1.2.3</string>\n\t<key>CFBundleVersion</key>\n\t<string>1.2.3</string>\n</dict>\n</plist>\n' >v/Info.plist
printf '[project]\nname = "x"\nversion = "1.2.3"\n\n[tool.other]\nversion = "0.1.0"\n' >v/pyproject.toml
printf 'APP_VERSION=1.2.3\n' >v/version.env
files=$'v/Cargo.toml\nv/Cargo.lock\nv/package.json\nv/metadata.json json:version-name\nv/metadata.json json:nested.deep.v\n# a comment\nv/Info.plist\nv/pyproject.toml\nv/version.env regex:^APP_VERSION=(.*)$'
expect "version files agree" 0 vp "$files" check
[[ "$(vp "$files" next --bump patch)" == 1.2.4 ]] && pass "bump patch" || fail "bump patch"
[[ "$(vp "$files" next --bump minor)" == 1.3.0 ]] && pass "bump minor" || fail "bump minor"
[[ "$(vp "$files" next --bump major)" == 2.0.0 ]] && pass "bump major" || fail "bump major"
[[ "$(vp "$files" next --bump none)" == 1.2.3 ]] && pass "bump none" || fail "bump none"
[[ "$(vp "$files" next --bump patch --version v2.0.0-rc.1)" == 2.0.0-rc.1 ]] && pass "an exact version wins" || fail "an exact version wins"
expect "an older version fails" 1 vp "$files" next --version 1.2.2
expect "a non-version fails" 1 vp "$files" next --version 1.2
expect "an unknown bump fails" 1 vp "$files" next --bump huge
expect "set writes every file" 0 vp "$files" set 1.3.0
expect "they agree afterwards" 0 vp "$files" check --expect 1.3.0
grep -q 'serde = { version = "1.0.0" }' v/Cargo.toml && pass "other Cargo.toml versions stay" || fail "other Cargo.toml versions stay"
[[ "$(grep -c '"1.3.0"' v/Cargo.lock)" == 1 ]] && grep -q 'version = "0.5.0"' v/Cargo.lock && pass "only workspace crates at the version move in Cargo.lock" || fail "only workspace crates at the version move in Cargo.lock"
grep -q '"version": "9.9.9"' v/package.json && pass "nested JSON fields stay" || fail "nested JSON fields stay"
[[ "$(grep -c '<string>1.3.0</string>' v/Info.plist)" == 2 ]] && pass "both plist versions move" || fail "both plist versions move"
grep -q 'version = "0.1.0"' v/pyproject.toml && pass "other TOML tables stay" || fail "other TOML tables stay"
grep -qx 'APP_VERSION=1.3.0' v/version.env && pass "regex files move" || fail "regex files move"
expect "a pre-release is set" 0 vp "$files" set 1.4.0-rc.1
[[ "$(grep -c '<string>1.4.0</string>' v/Info.plist)" == 2 ]] && pass "a plist holds a pre-release's numbers only" || fail "a plist holds a pre-release's numbers only"
grep -q '"version": "1.4.0-rc.1"' v/package.json && pass "other files hold the whole pre-release" || fail "other files hold the whole pre-release"
expect "a pre-release's files agree" 0 vp "$files" check --expect 1.4.0-rc.1
expect "the release after it is set" 0 vp "$files" set 1.4.0
expect "and its files agree" 0 vp "$files" check --expect 1.4.0
printf 'APP_VERSION=1.0.0\n' >v/version.env
expect "a disagreeing file fails" 1 vp "$files" check
expect "an unknown file needs a kind" 1 vp $'v/Cargo.toml\nv/version.env' check
expect "Cargo.lock can't come first" 1 vp $'v/Cargo.lock\nv/Cargo.toml' check
expect "no files fails" 1 vp "" check
expect "a missing file fails" 1 vp $'v/Cargo.toml\nv/missing.json' check
python3 -c "import sys; sys.path.insert(0, '$root/actions/version'); from version import bump, compare
assert bump('1.2.0-rc.1', 'patch') == '1.2.0'
assert bump('1.2.0-rc.1', 'minor') == '1.2.0'
assert bump('2.0.0-rc.1', 'major') == '2.0.0'
assert compare('1.0.0-rc.2', '1.0.0-rc.10') < 0 and compare('1.0.0', '1.0.0-rc.1') > 0" &&
    pass "pre-release arithmetic" || fail "pre-release arithmetic"

# version.sh, in a repository with a remote holding a tag
git init -q --bare origin.git
git init -q repo
(cd repo && git remote add origin ../origin.git && printf '{"version": "0.4.0"}\n' >package.json &&
    git add . && git -c user.name=t -c user.email=t@t commit -qm init && git tag v0.4.0 && git push -q origin HEAD:main v0.4.0)
release() {
    (cd repo && git checkout -q -- . && : >"$GITHUB_OUTPUT" &&
        env FILES="${FILES-package.json}" BUMP="${BUMP:-none}" VERSION="${WANT:-}" TAG_PREFIX=v DRY_RUN="${DRY:-false}" REPLACE="${REPLACE:-false}" \
            RELEASE_BRANCHES="${BRANCHES:-}" DEFAULT_BRANCH=main GITHUB_REF_TYPE="${REF_TYPE:-branch}" \
            GITHUB_REF_NAME="${REF:-main}" bash "$root/actions/version/version.sh")
}
output() { grep "^$1=" "$GITHUB_OUTPUT" | cut -d= -f2-; }
expect "a release of an existing tag fails" 1 release
REPLACE=true expect "replacing releases an existing tag" 0 release
[[ "$(output replacing)" == true && "$(output version)" == 0.4.0 && -z "$(output patch)" ]] &&
    pass "a replacement keeps the version and changes no files" || fail "a replacement keeps the version and changes no files"
BUMP=minor REPLACE=true expect "replacing allows a new version too" 0 release
[[ "$(output replacing)" == false ]] && pass "a new tag isn't a replacement" || fail "a new tag isn't a replacement"
BUMP=minor expect "a bump releases" 0 release
[[ "$(output version)" == 0.5.0 && "$(output tag)" == v0.5.0 && "$(output mode)" == next ]] && pass "the bump's version" || fail "the bump's version"
patch="$(output patch)"
(cd repo && git checkout -q -- . && base64 --decode <<<"$patch" | git apply --cached && git checkout -- . && git reset -q && grep -q 0.5.0 package.json) &&
    pass "the patch applies through the index" || fail "the patch applies through the index"
BUMP=minor REF=feature expect "a release off the default branch fails" 1 release
BUMP=minor REF=release/0.4 BRANCHES=$'release/*' expect "a release branch may release" 0 release
BUMP=minor REF=feature DRY=true expect "a dry run may run anywhere" 0 release
DRY=true expect "a dry run of a released version warns" 0 release
REF_TYPE=tag REF=v0.4.0 expect "a matching tag releases" 0 release
[[ "$(output mode)" == tag && -z "$(output patch)" ]] && pass "a tag changes nothing" || fail "a tag changes nothing"
REF_TYPE=tag REF=v0.4.1 expect "a tag the files don't hold fails" 1 release
REF_TYPE=tag REF=v0.4.0 BUMP=patch expect "a tag with a bump fails" 1 release
FILES="" BUMP=patch expect "with no files, a bump goes from the newest tag" 0 release
[[ "$(output version)" == 0.4.1 && -z "$(output patch)" ]] && pass "the newest tag's bump" || fail "the newest tag's bump"
FILES="" expect "with no files and no bump, it fails" 1 release

# check-files
mkdir dist
touch "dist/App-1.2.3-macos-universal.dmg" dist/install.sh "dist/My App-1.2.3.zip"
files() { DIRECTORY=dist EXPECTED="$1" VERSION=1.2.3 STRICT="$2" bash "$root/actions/check-files/check-files.sh"; }
all=$'App-{version}-macos-universal.dmg\ninstall.sh\nMy App-{version}.zip'
expect "every expected file passes" 0 files "$all" true
expect "a missing file fails" 1 files "$all"$'\nmissing-{version}.deb' true
expect "patterns match" 0 files $'App-*.dmg\n*.sh\nMy App-*.zip' true
touch dist/stray
expect "a stray file fails when strict" 1 files "$all" true
expect "a stray file passes when not strict" 0 files "$all" false
rm dist/stray

# checksums
expect "checksums are written" 0 env DIRECTORY=dist OUTPUT=SHA256SUMS bash "$root/actions/checksums/checksums.sh"
(cd dist && shasum -a 256 -c SHA256SUMS >/dev/null) && pass "checksums verify" || fail "checksums verify"
[[ "$(wc -l <dist/SHA256SUMS | tr -d ' ')" == 3 ]] && pass "checksums leave out themselves" || fail "checksums leave out themselves"

# render-template
printf 'version "@VERSION@"\nsha256 "@SHA@"\ndesc "@DESC@"\n' >template
render() { TEMPLATE=template OUTPUT="$1" VERSION=1.2.3 SUMS=dist/SHA256SUMS CHECKSUMS="$2" VALUES="$3" \
    bash "$root/actions/render-template/render.sh"; }
expect "a template renders" 0 render out/a.rb 'SHA=App-{version}-macos-universal.dmg' 'DESC=A & b / c'
grep -q 'desc "A & b / c"' out/a.rb && pass "values are literal" || fail "values are literal"
grep -q "sha256 \"$(awk '/dmg$/ { print $1 }' dist/SHA256SUMS)\"" out/a.rb && pass "checksums fill in" || fail "checksums fill in"
expect "an unknown file fails" 1 render out/b.rb 'SHA=nope.dmg' 'DESC=x'
expect "a placeholder left fails" 1 render out/c.rb 'SHA=App-{version}-macos-universal.dmg' ''
printf 'version "@VERSION@"\n' >template-version
expect "values and checksums may be unset" 0 env TEMPLATE=template-version OUTPUT=out/d.rb VERSION=1.2.3 \
    bash "$root/actions/render-template/render.sh"

# setup-tools' plan
# plan <output> <want> [VAR=value...]: the plan's output line <output>=<want>.
plan() {
    local name="$1" want="$2"
    shift 2
    : >"$GITHUB_OUTPUT"
    if ! env -i PATH="$PATH" GITHUB_OUTPUT="$GITHUB_OUTPUT" "$@" bash "$root/actions/setup-tools/plan.sh" >"$work/log" 2>&1; then
        fail "plan $* fails"; cat "$work/log"; return
    fi
    if grep -qxF "$name=$want" "$GITHUB_OUTPUT"; then pass "plan $*: $name=$want"; else fail "plan $*: $name=$want"; cat "$GITHUB_OUTPUT"; fi
}
plan_fails() { : >"$GITHUB_OUTPUT"; expect "plan $* fails" 1 env -i PATH="$PATH" GITHUB_OUTPUT="$GITHUB_OUTPUT" "$@" bash "$root/actions/setup-tools/plan.sh"; }
plan rust "" 
plan rust stable RUST=true
plan rust 1.86 RUST=1.86
plan rust stable RUST_TARGETS=wasm32-unknown-unknown
plan rust stable CARGO_TOOLS=wasm-bindgen-cli@0.2.100
plan_fails RUST=false CARGO_TOOLS=cargo-about
plan rust-targets "wasm32-unknown-unknown aarch64-apple-darwin" RUST_TARGETS=$'wasm32-unknown-unknown,\naarch64-apple-darwin'
plan cargo-tools-csv "wasm-bindgen-cli@0.2.100,tauri-cli@2" CARGO_TOOLS="wasm-bindgen-cli@0.2.100 tauri-cli@2"
mkdir -p ui
echo '{"packageManager": "pnpm@10.0.0"}' >ui/package.json
touch ui/pnpm-lock.yaml
plan node "lts/*" PNPM=true NODE_DIR=ui
plan node 22 NODE=22 PNPM=10 NODE_DIR=ui/
plan pnpm-package-json ui/package.json PNPM=true NODE_DIR=ui
plan pnpm-version 10 PNPM=10 NODE_DIR=ui
plan node-cache pnpm PNPM=true NODE_DIR=ui
plan node-lockfile ui/pnpm-lock.yaml PNPM=true NODE_DIR=ui
plan node-install "pnpm install --frozen-lockfile" PNPM=true NODE_DIR=ui
plan node-install "" PNPM=true NODE_DIR=ui NODE_INSTALL=false
plan node-install "pnpm run setup" PNPM=true NODE_DIR=ui NODE_INSTALL="pnpm run setup"
plan_fails NODE=22 NODE_DIR=ui
plan_fails PNPM=true NODE_DIR=missing
plan node-install "" NODE=22
plan python 3.x PIP_PACKAGES=dmgbuild
plan pip-packages "dmgbuild==1.6.5 pyyaml" PIP_PACKAGES="dmgbuild==1.6.5, pyyaml"
plan wix-extensions "WixToolset.Util.wixext/5.0.2 WixToolset.UI.wixext/5.0.1" WIX=5.0.2 WIX_EXTENSIONS="WixToolset.Util.wixext WixToolset.UI.wixext/5.0.1"
plan_fails WIX=true
plan_fails WIX_EXTENSIONS=WixToolset.Util.wixext
plan nsis any NSIS=true
plan nsis 3.10 NSIS=3.10
plan nsis "" NSIS=false
plan apt-packages "libgtk-3-dev rpm" APT_PACKAGES=$'libgtk-3-dev\nrpm'

# package-archive
mkdir -p arch
echo tool >arch/tool
archive() { OUTPUT="$1" FILES="$2" TOP="${3:-true}" VERSION=1.0.0 PLATFORM=linux-x86_64 OUTPUT_DIR=arch/out bash "$root/actions/package-archive/archive.sh"; }
expect "a tarball is packed" 0 archive 'tool-{version}-{platform}.tar.gz' $'arch/tool\narch/tool=>bin/tool2'
grep -qx 'tool-1.0.0-linux-x86_64/bin/tool2' <(tar -tzf arch/out/tool-1.0.0-linux-x86_64.tar.gz) && pass "renames land under the top folder" || fail "renames land under the top folder"
expect "no top folder" 0 archive 'flat.tar.gz' arch/tool false
grep -qx './tool' <(tar -tzf arch/out/flat.tar.gz) && pass "a flat archive" || fail "a flat archive"
expect "a missing file fails" 1 archive 'x.tar.gz' arch/missing
expect "an unknown format fails" 1 archive 'x.rar' arch/tool

# package-linux's file names, with a stand-in for nfpm that writes its --target
mkdir -p linux
printf 'name: "my-tool"\nversion: "${VERSION}"\n' >linux/nfpm.yaml
printf '#!/bin/sh\nwhile [ "$#" -gt 0 ]; do [ "$1" = --target ] && : >"$2"; shift; done\n' >linux/nfpm
chmod +x linux/nfpm
linux_names() { (export CONFIG=linux/nfpm.yaml FORMATS="deb rpm" OUTPUT_DIR="linux/$1" VERSION="$1" NFPM="$PWD/linux/nfpm" RPM_NAME="${2:-}"
    bash "$root/actions/package-linux/linux.sh" >/dev/null && ls "linux/$1" | LC_ALL=C sort | tr '\n' ' '); }
case "$(uname -m)" in x86_64 | amd64) debarch=amd64 rpmarch=x86_64 ;; *) debarch=arm64 rpmarch=aarch64 ;; esac
[[ "$(linux_names 1.2.0)" == "my-tool-1.2.0-1.$rpmarch.rpm my-tool_1.2.0_$debarch.deb " ]] &&
    pass "Linux packages are named by the version" || fail "Linux packages are named by the version"
[[ "$(linux_names 1.2.0-rc.1)" == "my-tool-1.2.0-rc.1-1.$rpmarch.rpm my-tool_1.2.0-rc.1_$debarch.deb " ]] &&
    pass "a pre-release's packages are named by {version} too" || fail "a pre-release's packages are named by {version} too"
[[ "$(linux_names 1.3.0-rc.1 '{name}-{pkgversion}.rpm')" == "my-tool-1.3.0~rc.1.rpm my-tool_1.3.0-rc.1_$debarch.deb " ]] &&
    pass "{pkgversion} is the packages' own form" || fail "{pkgversion} is the packages' own form"

# package-pkg's Distribution.xml filling: values are escaped and taken literally.
printf '<title>@TITLE@</title>\n<pkg-ref id="@PACKAGE_ID@" version="@VERSION@">@COMPONENT@</pkg-ref>\n<os-version min="@MINIMUM_SYSTEM_VERSION@"/> @TITLE@\n' >distribution.xml
expect "a Distribution.xml is filled" 0 env TITLE='Tom & Jerry <"Pro"> \1 it'"'"'s' PACKAGE_ID=com.example.app.pkg VERSION=1.2.0 \
    COMPONENT='A&B.pkg' MINIMUM_SYSTEM_VERSION=13.0 bash "$root/actions/package-pkg/fill-distribution.sh" distribution.xml filled.xml
[[ "$(head -n 1 filled.xml)" == '<title>Tom &amp; Jerry &lt;&quot;Pro&quot;&gt; \1 it&apos;s</title>' ]] &&
    pass "Distribution.xml values are XML-escaped and literal" || fail "Distribution.xml values are XML-escaped and literal"
grep -qF '<pkg-ref id="com.example.app.pkg" version="1.2.0">A&amp;B.pkg</pkg-ref>' filled.xml &&
    grep -qF '<os-version min="13.0"/> Tom &amp; Jerry' filled.xml && pass "every placeholder is filled, each time it appears" ||
    fail "every placeholder is filled, each time it appears"

# install.sh's PATH line, with its functions loaded and the question answered yes, and
# uninstall.sh taking the line back out.
sed '$d' "$root/templates/install/install.sh" >install-lib.sh
home="$work/home"
# GitHub's Linux runners set XDG_CONFIG_HOME, so the test sets its own.
path_setup() { (cd "$work" && unset ZDOTDIR && HOME="$home" XDG_CONFIG_HOME="$home/.config" SHELL="$1" PATH=/usr/bin:/bin sh -c '. ./install-lib.sh
    ask() { return 0; }; system=Linux modify_path="$1"; ensure_on_path "$HOME/.local/bin"' _ "${2:-true}"); }
mkdir -p "$home" && printf 'alias ll=ls\n' >"$home/.zshrc"
expect "install.sh adds a PATH line for zsh" 0 path_setup /bin/zsh
[[ "$(grep -c 'added by the {{APP_COMMAND}} installer' "$home/.zshrc")" == 1 ]] && grep -qF 'export PATH="$HOME/.local/bin:$PATH"' "$home/.zshrc" &&
    pass "the zsh line is marked and uses \$HOME" || fail "the zsh line is marked and uses \$HOME"
expect "install.sh run again" 0 path_setup /bin/zsh
[[ "$(grep -c 'added by the' "$home/.zshrc")" == 1 ]] && pass "the PATH line is added once" || fail "the PATH line is added once"
expect "install.sh adds a PATH line for fish" 0 path_setup /usr/bin/fish
grep -qF 'fish_add_path --global --path "$HOME/.local/bin"' "$home/.config/fish/conf.d/{{APP_COMMAND}}.fish" &&
    pass "fish gets a conf.d file" || fail "fish gets a conf.d file"
expect "install.sh with --no-modify-path" 0 path_setup /bin/bash false
[[ ! -e "$home/.bashrc" ]] && grep -qF 'export PATH="$HOME/.local/bin:$PATH"' "$work/log" &&
    pass "--no-modify-path prints the line and changes nothing" || fail "--no-modify-path prints the line and changes nothing"
expect "uninstall.sh runs with nothing installed" 0 env HOME="$home" XDG_CONFIG_HOME="$home/.config" bash "$root/templates/uninstall/uninstall.sh" --yes
[[ "$(cat "$home/.zshrc")" == "alias ll=ls" ]] && pass "uninstall.sh removes exactly the PATH line" || fail "uninstall.sh removes exactly the PATH line"
[[ ! -e "$home/.config/fish/conf.d/{{APP_COMMAND}}.fish" ]] && pass "uninstall.sh removes the fish file" || fail "uninstall.sh removes the fish file"

# push-commit: a push that another push beat is rebased and retried.
git init -q --bare tap.git
git clone -q tap.git tap-a 2>/dev/null
(cd tap-a && git checkout -q -b main && echo a >a.rb && git add a.rb && git -c user.name=t -c user.email=t@t commit -qm a && git push -q origin main)
git clone -q -b main tap.git tap-b
git clone -q -b main tap.git tap-c
(cd tap-a && echo a2 >a.rb && git add a.rb && git -c user.name=t -c user.email=t@t commit -qm a2 && git push -q origin main)
push_commit() { (cd "$1" && : >"$GITHUB_OUTPUT" && MESSAGE="$2" ATTEMPTS="${3:-3}" DELAY=0 GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t \
    GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t bash "$root/actions/push-commit/push.sh"); }
(cd tap-b && echo b >b.rb && git add b.rb)
expect "a refused push is rebased and retried" 0 push_commit tap-b "b"
[[ "$(output pushed)" == true ]] && pass "the retried push is reported" || fail "the retried push is reported"
[[ "$(git --git-dir=tap.git log --format=%s main | tr '\n' ' ')" == "b a2 a " ]] && pass "both pushes land" || fail "both pushes land"
(cd tap-c && echo b >b.rb && git add b.rb)
expect "a change the branch already holds pushes nothing" 0 push_commit tap-c "b again"
[[ "$(output pushed)" == false ]] && pass "an already-pushed change is reported" || fail "an already-pushed change is reported"
expect "nothing staged pushes nothing" 0 push_commit tap-b "nothing"
(cd tap-c && echo c1 >a.rb && git add a.rb && git -c user.name=t -c user.email=t@t commit -qm c1 && git push -q origin main)
(cd tap-a && echo x >a.rb && git add a.rb)
expect "a conflicting change fails" 1 push_commit tap-a "conflict"
(cd tap-b && git pull -q --rebase origin main && echo c >c.rb && git add c.rb)
(cd tap-a && git fetch -q origin main && git reset -q --hard origin/main && echo d >d.rb && git add d.rb && git -c user.name=t -c user.email=t@t commit -qm d && git push -q origin main)
expect "it gives up after its attempts" 1 push_commit tap-b "c" 1

# The Windows packaging helpers, where PowerShell is installed
if command -v pwsh >/dev/null; then
    echo "Write-Output 'hi'" >greeting.ps1
    defines() { FIXTURE_DIR=/work pwsh -NoProfile -Command ". '$root/actions/package-msi/common.ps1'; Get-Defines \$env:DEFINES | ForEach-Object { \"\$(\$_.Name)=\$(\$_.Value)\" }"; }
    [[ "$(DEFINES='{"BinDir": "${FIXTURE_DIR}\\bin", "On": true}' defines)" == $'BinDir=/work\\bin\nOn=true' ]] &&
        pass "defines from JSON expand variables" || fail "defines from JSON expand variables"
    [[ "$(DEFINES=$'A=1\nB=x=y' defines)" == $'A=1\nB=x=y' ]] && pass "defines from lines" || fail "defines from lines"
    [[ "$(DEFINES='"A=${FIXTURE_DIR}"' defines)" == 'A=/work' ]] && pass "defines from a JSON string" || fail "defines from a JSON string"
    encoded="$(DEFINES="G=powershell-encoded:greeting.ps1" defines)"
    [[ "$(pwsh -NoProfile -EncodedCommand "${encoded#G=}")" == hi ]] && pass "powershell-encoded defines run" || fail "powershell-encoded defines run"

    # sign-windows: the command sees only the signing secrets, by their own names.
    echo exe >tool.exe
    sign() { COMMAND='Add-Content signed.log "$env:SHIP_SIGN_FILE $env:CERT_PASSWORD $env:OTHER"' FILES=tool.exe \
        SHIP_SECRETS="$1" SECRET_NAMES="$2" pwsh -NoProfile -File "$root/actions/sign-windows/sign.ps1"; }
    rm -f signed.log
    expect "sign-windows signs with NAME=value secrets" 0 sign $'CERT_PASSWORD=p=w\nOTHER=x' CERT_PASSWORD
    grep -q 'tool.exe p=w x$' signed.log && pass "sign-windows passes the secrets as variables" || fail "sign-windows passes the secrets as variables"
    grep -qx '::add-mask::p=w' "$work/log" && pass "sign-windows masks each secret" || fail "sign-windows masks each secret"
    rm -f signed.log
    expect "sign-windows takes a JSON object" 0 sign '{"CERT_PASSWORD": "j"}' ""
    grep -q 'tool.exe j $' signed.log && pass "sign-windows reads JSON secrets" || fail "sign-windows reads JSON secrets"
    expect "sign-windows refuses a missing secret" 1 sign 'OTHER=x' "CERT_PASSWORD"
    expect "sign-windows refuses a bad name" 1 sign 'BAD-NAME=x' ""

    # The install and uninstall templates at least parse.
    # shellcheck disable=SC2016 # PowerShell's own variables
    printf '%s\n' '$errors = $null' \
        '$null = [System.Management.Automation.Language.Parser]::ParseFile($args[0], [ref]$null, [ref]$errors)' \
        'if ($errors) { $errors; exit 1 }' >parse.ps1
    parse() { pwsh -NoProfile -File parse.ps1 "$1"; }
    expect "install.ps1 parses" 0 parse "$root/templates/install/install.ps1"
    expect "uninstall.ps1 parses" 0 parse "$root/templates/uninstall/uninstall.ps1"
else
    echo "skip the Windows packaging helpers (no pwsh)"
fi

# set-env, where PowerShell is installed
if command -v pwsh >/dev/null; then
    setenv() { : >"$work/env"; VARIABLES="$1" GITHUB_ENV="$work/env" SHIP_SIGN_IDENTITY=ABC123 pwsh -NoProfile -File "$root/actions/set-env/set-env.ps1"; }
    # The value set for a name in the env file.
    env_value() { awk -v name="$1" 'index($0, name "<<") == 1 { d = substr($0, length(name) + 3); getline; print; exit }' "$work/env"; }
    expect "set-env sets nothing for null" 0 setenv null
    [[ ! -s "$work/env" ]] && pass "set-env writes nothing for null" || fail "set-env writes nothing for null"
    expect "set-env sets variables" 0 setenv '{"MY_ID": "${SHIP_SIGN_IDENTITY}", "PLAIN": "a $b ${UNSET_X} c", "ON": true, "N": 3}'
    [[ "$(env_value MY_ID)" == ABC123 ]] && pass "set-env expands references" || fail "set-env expands references"
    [[ "$(env_value PLAIN)" == 'a $b  c' ]] && pass "set-env leaves other dollars alone" || fail "set-env leaves other dollars alone"
    [[ "$(env_value ON)" == true && "$(env_value N)" == 3 ]] && pass "set-env takes booleans and numbers" || fail "set-env takes booleans and numbers"
    expect "set-env refuses a bad name" 1 setenv '{"BAD-NAME": "x"}'
    expect "set-env refuses a nested value" 1 setenv '{"X": {"y": 1}}'
    expect "set-env refuses a list" 1 setenv '["X"]'
else
    echo "skip set-env (no pwsh)"
fi

if ((failures)); then
    echo "$failures failed"
    exit 1
fi
echo "All passed."
