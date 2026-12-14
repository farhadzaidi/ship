#!/bin/sh
# Installs {{APP_NAME}} on a Mac or a Linux PC, or updates it to the latest release. Attach
# this script to each release, so people can run:
#
#   curl -fsSL https://github.com/{{OWNER}}/{{REPO}}/releases/latest/download/install.sh | sh
#
# Options, after `sh -s --` in that command (`... | sh -s -- --no-open`). They're examples:
# keep the ones that fit the project, and drop the rest here and in main().
#   --dmg               on macOS, copy the app from the disk image instead of running the .pkg
#   --tarball           copy the tarball's files into ~/.local instead of installing a package
#   --system            put the tarball's files in /usr/local, for every user (asks for sudo)
#   --no-modify-path    never offer to add the command's folder to PATH; print the line instead
#   --no-open           don't open the app afterwards
#
# It downloads the latest release's file for this computer into a temporary folder, checks
# it against the release's SHA256SUMS, and installs it. Run again, it updates the same way it
# installed before, or says it's up to date. A copy from Homebrew is left to `brew upgrade`.
# When the command lands in a folder that isn't on PATH (~/.local/bin, usually), it asks
# before adding one marked line to the shell's startup file, which uninstall.sh removes.
#
# Written for any POSIX sh, since the command above pipes it to sh. Nothing runs before the
# last line, so a download cut short runs nothing.
set -u

# ==== Configuration: fill these in once ==========================================
# File names may hold {version}, {arch} (x86_64 or aarch64 on Linux, arm64 or x86_64 on
# macOS), and {deb_arch} (amd64 or arm64). An empty name means that file isn't offered.
app_name='{{APP_NAME}}'
# gui: an app that can be opened afterwards; cli: a command-line tool.
app_kind='{{APP_KIND}}'
# The command the app installs, such as my-app.
app_command='{{APP_COMMAND}}'
releases_default='https://github.com/{{OWNER}}/{{REPO}}/releases'
# What comes before the version in a release tag.
tag_prefix=v
# An environment variable that points the script at a local copy of the releases, for tests.
releases_override_var='{{ENV_PREFIX}}_RELEASES_URL'
# A file every release holds, whose name carries the version: how the latest version is found.
version_anchor='{{APP_NAME}}-{version}-macos-universal.pkg'

# macOS
macos_pkg='{{APP_NAME}}-{version}-macos-universal.pkg'
macos_dmg='{{APP_NAME}}-{version}-macos-universal.dmg'
macos_tarball=''
macos_default_format=pkg            # pkg, dmg, or tarball
minimum_macos='{{MINIMUM_MACOS}}'   # such as 14.0; empty for no check
bundle_id='{{BUNDLE_ID}}'
app_bundle='/Applications/{{APP_NAME}}.app'
# The app's name inside the disk image.
dmg_app='{{APP_NAME}}.app'

# Linux
linux_deb='{{PACKAGE_NAME}}_{version}_{deb_arch}.deb'
linux_rpm='{{PACKAGE_NAME}}-{version}-1.{arch}.rpm'
linux_tarball='{{PACKAGE_NAME}}-{version}-linux-{arch}.tar.gz'
# The deb and rpm package name.
package='{{PACKAGE_NAME}}'
# The oldest glibc the Linux builds run on (that of the build machine); empty for no check.
minimum_glibc='{{MINIMUM_GLIBC}}'

# Tarballs hold one top folder named like the file without .tar.gz. With tarball_tree=usr,
# that folder's usr/ (a /usr-style tree with bin/ and share/) is copied into ~/.local (or
# /usr/local with --system); with tarball_tree empty, the folder holds the command itself
# (ship's archive for a command-line tool), which goes into ~/.local/bin.
tarball_tree=usr

# Homebrew: the cask or formula name, and which it is. Empty name: no Homebrew check.
brew_name='{{CASK}}'
brew_kind=cask                      # cask or formula

# The comment on the line this adds to a shell's startup file to put the command on PATH;
# uninstall.sh removes the line it marks. Keep the two scripts' markers the same.
path_marker="added by the $app_command installer"
# ==== End of configuration =======================================================

# ---- Hooks for app-specific steps. Each is a no-op until the project fills it in. ----

# Runs after any password prompt and right before the files are replaced: for example, stop a
# running copy of the app so it can be replaced, and set was_running=true.
before_install() {
    :
}

# Runs once the new version is in place: for example, start the app again if it was running.
after_install() {
    :
}

# Prints the version of an installed command-line copy at $1, or nothing.
installed_cli_version() {
    "$1" --version 2>/dev/null | sed -n 's/.*\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\).*/\1/p' | head -n 1
}

# ---- The rest uses only the settings above. ----

say() {
    printf '%s\n' "$*"
}

fail() {
    say "$*"
    exit 1
}

# Whether version $1 is older than version $2, both numbers joined by dots.
older() {
    [ "$1" != "$2" ] &&
        [ "$(printf '%s\n%s\n' "$1" "$2" | sort -t. -k1,1n -k2,2n -k3,3n | head -n 1)" = "$1" ]
}

# Runs a command, showing what it said only if it fails.
quietly() {
    "$@" </dev/null >"$work/output" 2>&1 || {
        cat "$work/output"
        return 1
    }
}

fetch() {
    curl -fsSL --retry 2 -o "$2" "$1"
}

# A file name template with this release's values filled in.
file_name() {
    printf '%s' "$1" | sed -e "s/{version}/$version/g" -e "s/{arch}/$arch/g" -e "s/{deb_arch}/$deb_arch/g"
}

# Downloads the release's file $1 into the work folder and checks it against SHA256SUMS.
download() {
    say "Downloading $1…"
    fetch "$releases/download/$tag_prefix$version/$1" "$work/$1" ||
        fail "Couldn't download $1. Check your connection and try again."
    expected="$(awk -v name="$1" '{ file = $2; sub(/^\*/, "", file); if (file == name) { print tolower($1); exit } }' "$work/SHA256SUMS")"
    if command -v sha256sum >/dev/null 2>&1; then
        actual="$(sha256sum "$work/$1" | cut -d ' ' -f 1)"
    else
        actual="$(shasum -a 256 "$work/$1" | cut -d ' ' -f 1)"
    fi
    [ -n "$expected" ] && [ "$expected" = "$actual" ] ||
        fail "$1 doesn't match the release's SHA256SUMS, so it wasn't installed. Try again later."
}

# Stops when version $1 is already installed, or newer than the release.
stop_if_current() {
    [ -n "$1" ] || return 0
    if [ "$1" = "$version" ]; then
        say "$app_name $version is already installed, the latest release."
        exit 0
    fi
    if older "$version" "$1"; then
        say "$app_name $1 is installed, which is newer than the latest release, $version."
        exit 0
    fi
}

done_message() {
    if [ -n "$1" ]; then
        say "Updated $app_name from $1 to $version."
    else
        say "Installed $app_name $version."
    fi
}

# Starts a program apart from this terminal, so closing it leaves the program running.
start_in_background() {
    if command -v setsid >/dev/null 2>&1; then
        setsid "$@" </dev/null >/dev/null 2>&1 &
    else
        nohup "$@" </dev/null >/dev/null 2>&1 &
    fi
}

# Stops when Homebrew installed the app; Homebrew updates it.
check_homebrew() {
    [ -n "$brew_name" ] || return 0
    folder=Cellar
    [ "$brew_kind" = cask ] && folder=Caskroom
    for brew in "$(command -v brew 2>/dev/null)" /opt/homebrew/bin/brew /usr/local/bin/brew \
        /home/linuxbrew/.linuxbrew/bin/brew; do
        if [ -n "$brew" ] && [ -d "${brew%/bin/brew}/$folder/$brew_name" ]; then
            flag=''
            [ "$brew_kind" = cask ] && flag=' --cask'
            fail "$app_name is installed with Homebrew, so update it with brew upgrade$flag $brew_name."
        fi
    done
}

# Where an earlier tarball install put the command: ~/.local or /usr/local, or nothing.
installed_tarball_prefix() {
    for candidate in "$HOME/.local" /usr/local; do
        if [ -x "$candidate/bin/$app_command" ]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}

# Copies the tarball's files into $prefix, each renamed over the old one, which a running
# program allows. Sets `program`.
install_tarball() {
    tar -xzf "$work/$1" -C "$work" || fail "Couldn't unpack $1."
    top="$work/${1%.tar.gz}"
    if [ -n "$tarball_tree" ]; then
        tree="$top/$tarball_tree"
    else
        # The command alone, at the top: it goes into bin/.
        tree="$work/flat"
        mkdir -p "$tree/bin" && cp -p "$top/$app_command" "$tree/bin/$app_command" 2>/dev/null ||
            fail "$1 doesn't hold $app_command where expected."
    fi
    [ -d "$tree" ] || fail "$1 doesn't hold $app_name's files where expected."
    as=''
    if ! { mkdir -p "$prefix" && [ -w "$prefix" ]; } 2>/dev/null; then
        say "Copying $app_name into $prefix needs your password for sudo."
        as=sudo
        sudo true || fail "$app_name wasn't installed."
    fi
    before_install
    say "Copying $app_name into $prefix…"
    for path in $(cd "$tree" && find . -type f); do
        if ! { $as mkdir -p "$(dirname "$prefix/$path")" &&
            $as cp -p "$tree/$path" "$prefix/$path.new" &&
            $as mv -f "$prefix/$path.new" "$prefix/$path"; }; then
            fail "Couldn't copy $app_name into $prefix."
        fi
    done
    program="$prefix/bin/$app_command"
    ensure_on_path "$prefix/bin"
}

# The startup files of the user's shell, one per line, where a PATH line goes.
shell_profiles() {
    case "$(basename "${SHELL:-sh}")" in
        bash)
            printf '%s\n' "$HOME/.bashrc"
            # Terminal windows on macOS start login shells, which read .bash_profile instead.
            [ "$system" = Darwin ] && [ -f "$HOME/.bash_profile" ] && printf '%s\n' "$HOME/.bash_profile"
            ;;
        zsh) printf '%s\n' "${ZDOTDIR:-$HOME}/.zshrc" ;;
        fish) printf '%s\n' "${XDG_CONFIG_HOME:-$HOME/.config}/fish/conf.d/$app_command.fish" ;;
        *) printf '%s\n' "$HOME/.profile" ;;
    esac
}

# The marked line that puts folder $2 on PATH, in startup file $1's language.
path_line() {
    case "$1" in
        *.fish) printf 'fish_add_path --global --path "%s" # %s\n' "$2" "$path_marker" ;;
        *) printf 'export PATH="%s:$PATH" # %s\n' "$2" "$path_marker" ;;
    esac
}

# Asks a question on the terminal, even when this script came through a pipe; Enter means
# yes. Fails when there's no terminal to ask in.
ask() {
    { printf '%s [Y/n] ' "$1" >/dev/tty && read -r answer </dev/tty; } 2>/dev/null || return 1
    case "$answer" in
        [nN]*) return 1 ;;
        *) return 0 ;;
    esac
}

# Makes sure folder $1 is on PATH in new terminals: when it isn't already, offers to add a
# marked line to the shell's startup files, or prints the line to add.
ensure_on_path() {
    case ":$PATH:" in
        *":$1:"*) return 0 ;;
    esac
    written="$1"
    case "$1" in
        "$HOME"/*) written="\$HOME${1#"$HOME"}" ;;
    esac
    profiles="$(shell_profiles)"
    first="$(printf '%s\n' "$profiles" | head -n 1)"
    if grep -qF "$path_marker" "$first" 2>/dev/null; then
        say "Open a new terminal to run $app_command, or run: export PATH=\"$written:\$PATH\""
        return 0
    fi
    if $modify_path && ask "$1 isn't on your PATH. Add it in $(printf '%s\n' "$profiles" | tr '\n' ' ' | sed 's/ $//')?"; then
        printf '%s\n' "$profiles" | while IFS= read -r profile; do
            grep -qF "$path_marker" "$profile" 2>/dev/null && continue
            mkdir -p "$(dirname "$profile")" && printf '\n%s\n' "$(path_line "$profile" "$written")" >>"$profile" ||
                say "Couldn't add a line to $profile."
        done
        say "Added $1 to your PATH. Open a new terminal, or run: export PATH=\"$written:\$PATH\""
    else
        say "$1 isn't on your PATH. To run $app_command, add this line to $first:"
        say "  $(path_line "$first" "$written")"
    fi
}

check_macos() {
    case "$(uname -m)" in
        arm64) arch=arm64 ;;
        x86_64) arch=x86_64 ;;
        *) fail "$app_name doesn't run on $(uname -m) Macs." ;;
    esac
    deb_arch=''
    macos="$(sw_vers -productVersion)"
    if [ -n "$minimum_macos" ] && older "$macos" "$minimum_macos"; then
        fail "$app_name needs macOS $minimum_macos or later, and this Mac has $macos."
    fi
}

install_macos() {
    installed=''
    if [ "$format" = tarball ] || { [ -z "$format" ] && [ "$macos_default_format" = tarball ]; }; then
        format=tarball
        [ -n "$macos_tarball" ] || fail "There's no tarball for macOS."
        if ! $system_wide && existing="$(installed_tarball_prefix)"; then prefix="$existing"; fi
        [ -x "$prefix/bin/$app_command" ] && installed="$(installed_cli_version "$prefix/bin/$app_command")"
        stop_if_current "$installed"
        file="$(file_name "$macos_tarball")"
        download "$file"
        install_tarball "$file"
        done_message "$installed"
        after_install
        return
    fi

    if [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app_bundle/Contents/Info.plist" 2>/dev/null)" = "$bundle_id" ]; then
        installed="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app_bundle/Contents/Info.plist" 2>/dev/null)"
    fi
    stop_if_current "$installed"
    [ -n "$format" ] || format="$macos_default_format"

    if [ "$format" = dmg ]; then
        [ -n "$macos_dmg" ] || fail "There's no disk image for macOS."
        file="$(file_name "$macos_dmg")"
        download "$file"
        mkdir "$work/disk"
        hdiutil attach -quiet -nobrowse -noautoopen -readonly -mountpoint "$work/disk" "$work/$file" ||
            fail "Couldn't open $file."
        mounted="$work/disk"
        # A copy from the .pkg belongs to root, and /Applications may need an administrator.
        as=''
        if [ ! -w "$(dirname "$app_bundle")" ] || { [ -e "$app_bundle" ] && [ "$(stat -f %u "$app_bundle")" != "$(id -u)" ]; }; then
            say "Copying $app_name into $(dirname "$app_bundle") needs your password for sudo."
            as=sudo
            sudo true || fail "$app_name wasn't installed."
        fi
        before_install
        say "Copying $app_name into $(dirname "$app_bundle")…"
        staged="$(dirname "$app_bundle")/.$(basename "$app_bundle").new"
        if ! { $as rm -rf "$staged" && $as ditto "$mounted/$dmg_app" "$staged" &&
            $as rm -rf "$app_bundle" && $as mv "$staged" "$app_bundle"; }; then
            fail "Couldn't copy $app_name into $(dirname "$app_bundle")."
        fi
        hdiutil detach -quiet "$mounted" && mounted=''
    else
        [ -n "$macos_pkg" ] || fail "There's no installer package for macOS."
        file="$(file_name "$macos_pkg")"
        download "$file"
        say "Installing $app_name with the macOS installer needs your password for sudo."
        sudo true || fail "$app_name wasn't installed."
        before_install
        sudo installer -pkg "$work/$file" -target / >/dev/null || fail "$app_name wasn't installed."
    fi
    done_message "$installed"
    after_install
    if [ "$app_kind" = gui ] && $open; then
        say "Opening $app_name…"
        open "$app_bundle"
    fi
}

check_linux() {
    case "$(uname -m)" in
        x86_64 | amd64) arch=x86_64 deb_arch=amd64 ;;
        aarch64 | arm64) arch=aarch64 deb_arch=arm64 ;;
        *) fail "$app_name runs on x86_64 and Arm64 PCs, and this one is $(uname -m)." ;;
    esac
    [ -n "$minimum_glibc" ] || return 0
    glibc="$(getconf GNU_LIBC_VERSION 2>/dev/null | sed -n 's/^glibc //p')"
    [ -n "$glibc" ] || fail "$app_name needs glibc $minimum_glibc or later, and this system doesn't use glibc."
    older "$glibc" "$minimum_glibc" && fail "$app_name needs glibc $minimum_glibc or later, and this system has $glibc."
    return 0
}

install_linux() {
    # How it's installed already is how it's updated.
    installed=''
    installed_from=''
    if [ -n "$package" ] && command -v dpkg-query >/dev/null 2>&1 &&
        dpkg-query -W -f '${Status}' "$package" 2>/dev/null | grep -q ' installed$'; then
        installed_from=deb
        installed="$(dpkg-query -W -f '${Version}' "$package")"
    elif [ -n "$package" ] && command -v rpm >/dev/null 2>&1 && rpm -q "$package" >/dev/null 2>&1; then
        installed_from=rpm
        installed="$(rpm -q --qf '%{VERSION}' "$package")"
    elif existing="$(installed_tarball_prefix)"; then
        installed_from=tarball
        $system_wide || prefix="$existing"
        installed="$(installed_cli_version "$prefix/bin/$app_command")"
    fi
    if [ -n "$installed_from" ] && [ -n "$format" ] && [ "$format" != "$installed_from" ]; then
        fail "$app_name is installed from the .$installed_from. Run this without --$format to update it, or uninstall $app_name first."
    fi
    if [ -z "$format" ]; then
        if [ -n "$installed_from" ]; then
            format="$installed_from"
        elif [ -n "$linux_deb" ] && command -v dpkg >/dev/null 2>&1; then
            format=deb
        elif [ -n "$linux_rpm" ] && command -v rpm >/dev/null 2>&1; then
            format=rpm
        else
            format=tarball
        fi
        if [ "$format" != tarball ] && [ -z "$installed_from" ] && ! command -v sudo >/dev/null 2>&1; then
            say "sudo isn't installed, so $app_name goes into ~/.local instead of being installed as a package."
            format=tarball
        fi
    fi
    stop_if_current "$installed"

    case "$format" in
        deb) template="$linux_deb" ;;
        rpm) template="$linux_rpm" ;;
        *) template="$linux_tarball" ;;
    esac
    [ -n "$template" ] || fail "There's no .$format for Linux."
    file="$(file_name "$template")"
    download "$file"

    if [ "$format" = tarball ]; then
        install_tarball "$file"
    else
        # The package managers run as root, which can't always read a private folder.
        chmod 755 "$work" && chmod 644 "$work/$file"
        say "Installing the .$format needs your password for sudo."
        sudo true || fail "$app_name wasn't installed."
        before_install
        say "Installing the .$format, with anything it needs…"
        if [ "$format" = deb ] && command -v apt-get >/dev/null 2>&1; then
            quietly sudo apt-get install -y "$work/$file"
        elif [ "$format" = deb ]; then
            quietly sudo dpkg -i "$work/$file"
        elif command -v dnf >/dev/null 2>&1; then
            quietly sudo dnf install -y "$work/$file"
        elif command -v zypper >/dev/null 2>&1; then
            quietly sudo zypper --non-interactive install --allow-unsigned-rpm "$work/$file"
        else
            quietly sudo rpm -U "$work/$file"
        fi || fail "$app_name wasn't installed."
        program="/usr/bin/$app_command"
    fi
    done_message "$installed"
    after_install
    if [ "$app_kind" = gui ] && $open && [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
        say "Opening $app_name…"
        start_in_background "$program"
    fi
}

cleanup() {
    [ -n "${mounted:-}" ] && hdiutil detach -quiet -force "$mounted"
    [ -n "${work:-}" ] && rm -rf "$work"
}

main() {
    format=''
    open=true
    system_wide=false
    modify_path=true
    for argument in "$@"; do
        case "$argument" in
            --dmg) format=dmg ;;
            --tarball) format=tarball ;;
            --system) system_wide=true ;;
            --no-modify-path) modify_path=false ;;
            --no-open) open=false ;;
            -h | --help)
                say "Installs or updates $app_name from its latest release."
                say "Options: --dmg (macOS disk image), --tarball (into ~/.local), --system (into /usr/local),"
                say "--no-modify-path (print the PATH line instead of offering to add it), --no-open."
                exit 0
                ;;
            *) fail "$argument isn't an option. Use --dmg, --tarball, --system, --no-modify-path, --no-open, or none." ;;
        esac
    done
    prefix="$HOME/.local"
    if $system_wide; then
        prefix=/usr/local
        [ -n "$format" ] || format=tarball
        [ "$format" = tarball ] || fail "--system is for the tarball; packages install for every user already."
    fi

    eval "releases=\${$releases_override_var:-}" 2>/dev/null || releases=''
    [ -n "$releases" ] || releases="$releases_default"

    system="$(uname -s)"
    case "$system" in
        Darwin) ;;
        Linux) [ "$format" = dmg ] && fail "--dmg is for macOS. On Linux, use --tarball or neither." ;;
        *) fail "This installs $app_name on macOS and Linux. On Windows, use install.ps1." ;;
    esac
    [ "$(id -u)" != 0 ] || fail "Run this as yourself, not as root. It asks for your password when it needs sudo."
    command -v curl >/dev/null 2>&1 || fail "This needs curl. Install it with your package manager, then run this again."
    check_homebrew
    if [ "$system" = Darwin ]; then
        check_macos
    else
        check_linux
    fi

    work="$(mktemp -d "${TMPDIR:-/tmp}/$app_command-install.XXXXXX")" || fail "Couldn't make a temporary folder."
    mounted=''
    # shellcheck disable=SC2034 # set by before_install and read by after_install, once filled in
    was_running=false
    program=''
    trap cleanup EXIT
    trap 'exit 1' HUP INT TERM

    say "Finding the latest release…"
    fetch "$releases/latest/download/SHA256SUMS" "$work/SHA256SUMS" ||
        fail "Couldn't reach GitHub to find the latest release. Check your connection and try again."
    anchor="$(printf '%s' "$version_anchor" | sed -e 's/[].[*^$\\/]/\\&/g' -e 's/{version}/\\([0-9][0-9.]*\\)/')"
    version="$(sed -n "s/^[0-9a-fA-F]\{64\} [ *]$anchor\$/\1/p" "$work/SHA256SUMS" | head -n 1)"
    [ -n "$version" ] || fail "The latest release doesn't list $app_name's files. Try again later."
    say "The latest release is $app_name $version."

    if [ "$system" = Darwin ]; then
        install_macos
    else
        install_linux
    fi
}

main "$@"
