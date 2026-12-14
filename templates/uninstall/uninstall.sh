#!/bin/bash
# Removes {{APP_NAME}} from a Mac or a Linux PC, however it was installed. Attach this script
# to each release, so people can run:
#
#   /bin/bash -c "$(curl -fsSL https://github.com/{{OWNER}}/{{REPO}}/releases/latest/download/uninstall.sh)"
#
# Options, after `_` in that command (`... uninstall.sh)" _ --delete-settings`):
#   --delete-settings   delete the settings too; they're kept otherwise
#   --yes               answer yes to every question
#
# The app's own `uninstall` command is the one place that knows how to remove it: this finds
# the installed program and runs `<command> uninstall` with the options. A self-contained tool
# without that command (has_uninstall_command=false) is removed here instead. Without a
# program to run, it offers to delete the files the app left, keeping the settings unless
# asked not to. Either way it removes the PATH line install.sh added, if any.
set -uo pipefail

# ==== Configuration: fill these in once ==========================================
app_name='{{APP_NAME}}'
app_command='{{APP_COMMAND}}'
bundle_id='{{BUNDLE_ID}}'
# Where the program may be: on macOS, folders holding the .app; on Linux, folders holding
# the command.
macos_app_folders=(/Applications "$HOME/Applications")
macos_app_name='{{APP_NAME}}.app'
# The command inside the .app, relative to its Contents folder.
macos_program="MacOS/$app_command"
linux_program_folders=(/usr/bin "$HOME/.local/bin" /usr/local/bin)
# The receipt the .pkg installer leaves (its package identifier); empty without a .pkg.
pkg_receipt='{{BUNDLE_ID}}.pkg'
# Whether the program has an `uninstall` command; false for a self-contained tool, which
# this removes itself (a copy from a Linux package is left to the package manager).
has_uninstall_command=true
linux_package='{{PACKAGE_NAME}}'
# The comment on the PATH line install.sh adds to shell startup files; the same as there.
path_marker="added by the $app_command installer"

# What the app leaves behind, for when its program is already gone. The settings folder is
# kept unless --delete-settings is given; the other folders are offered for deletion.
macos_settings_folder="$HOME/Library/Application Support/{{APP_NAME}}"
macos_other_folders=("$HOME/Library/Logs/{{APP_NAME}}" "$HOME/Library/Caches/$bundle_id")
linux_settings_folder="${XDG_CONFIG_HOME:-$HOME/.config}/$app_command"
linux_other_folders=("${XDG_STATE_HOME:-$HOME/.local/state}/$app_command" "${XDG_CACHE_HOME:-$HOME/.cache}/$app_command")
# ==== End of configuration =======================================================

delete_settings=false
assume_yes=false
for argument in "$@"; do
    case "$argument" in
        --delete-settings) delete_settings=true ;;
        --yes) assume_yes=true ;;
        -h | --help)
            echo "Removes $app_name. Options: --delete-settings (delete the settings too), --yes."
            exit 0
            ;;
        *)
            echo "$argument isn't an option. Use --delete-settings, --yes, or neither."
            exit 2
            ;;
    esac
done

say() {
    printf '%s\n' "$*"
}

# Asks a yes-or-no question on the terminal, even when this script came through a pipe.
ask() {
    $assume_yes && return 0
    local answer
    if ! { printf '%s [y/N] ' "$1" >/dev/tty && read -r answer </dev/tty; } 2>/dev/null; then
        say "There's no terminal to ask in. Run this in a terminal, or add --yes."
        exit 1
    fi
    [[ "$answer" == [yY]* ]]
}

# The installed program, if there is one.
find_program() {
    local folder app
    case "$(uname -s)" in
        Darwin)
            for folder in "${macos_app_folders[@]}"; do
                app="$folder/$macos_app_name"
                if [[ -x "$app/Contents/$macos_program" ]] &&
                    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist" 2>/dev/null)" == "$bundle_id" ]]; then
                    echo "$app/Contents/$macos_program"
                    return
                fi
            done
            ;;
        Linux)
            for folder in "${linux_program_folders[@]}"; do
                if [[ -x "$folder/$app_command" ]]; then
                    echo "$folder/$app_command"
                    return
                fi
            done
            ;;
    esac
}

# Runs `<program> uninstall` with this script's options. Its questions go to the terminal,
# even when this script came through a pipe.
uninstall_with() {
    local program="$1"
    shift
    if { : </dev/tty; } 2>/dev/null; then
        "$program" uninstall "$@" </dev/tty
    else
        "$program" uninstall "$@"
    fi
}

# Without the program, offers to delete the files it left.
leftovers() {
    local settings found=() folder
    if [[ "$(uname -s)" == Darwin ]]; then
        settings="$macos_settings_folder"
        for folder in "${macos_other_folders[@]}"; do [[ -e "$folder" ]] && found+=("$folder"); done
    else
        settings="$linux_settings_folder"
        for folder in "${linux_other_folders[@]}"; do [[ -e "$folder" ]] && found+=("$folder"); done
    fi
    if $delete_settings && [[ -e "$settings" ]]; then
        found+=("$settings")
    fi
    if [[ ${#found[@]} -eq 0 ]]; then
        if [[ -e "$settings" ]]; then
            say "Your settings are still in $settings. Add --delete-settings to delete them."
        fi
        return
    fi
    say "$app_name's files are still here:"
    printf '  %s\n' "${found[@]}"
    if ask "Delete them?"; then
        rm -rf -- "${found[@]}" && say "Deleted them."
    fi
}

# Removes the program itself, for a tool without an uninstall command.
remove_program() {
    local program="$1" target="$1" as=""
    if [[ "$(dirname "$program")" == /usr/bin ]]; then
        say "$app_name came from a package. Remove it with your package manager: sudo apt remove $linux_package, or sudo dnf remove $linux_package."
        return 1
    fi
    [[ "$program" == *.app/Contents/* ]] && target="${program%%.app/Contents/*}.app"
    ask "Remove $target?" || return 1
    if [[ ! -w "$(dirname "$target")" ]]; then
        say "Removing it needs your password for sudo."
        as=sudo
    fi
    $as rm -rf -- "$target" && say "Removed $target."
}

# Removes the line install.sh added to put the program's folder on PATH, from each startup
# file that has it. Each file is rewritten in place, so a linked startup file stays linked.
remove_path_lines() {
    local profile kept fish="${XDG_CONFIG_HOME:-$HOME/.config}/fish/conf.d/$app_command.fish"
    for profile in "$HOME/.bashrc" "$HOME/.bash_profile" "${ZDOTDIR:-$HOME}/.zshrc" "$HOME/.profile"; do
        [[ -f "$profile" ]] && grep -qF "$path_marker" "$profile" || continue
        kept="$(grep -vF "$path_marker" "$profile")"
        printf '%s\n' "$kept" >"$profile" && say "Removed $app_name's PATH line from $profile."
    done
    if [[ -f "$fish" ]] && grep -qF "$path_marker" "$fish"; then
        rm -f "$fish" && say "Removed $fish."
    fi
}

# A receipt the .pkg installer left after its app was deleted by hand.
forget_receipt() {
    [[ -n "$pkg_receipt" && "$(uname -s)" == Darwin ]] || return 0
    pkgutil --pkg-info "$pkg_receipt" >/dev/null 2>&1 || return 0
    ask "$app_name's installer left a receipt. Forgetting it needs your password for sudo. Go on?" || return 0
    sudo pkgutil --forget "$pkg_receipt" >/dev/null && say "Forgot the installer's receipt."
}

case "$(uname -s)" in
    Darwin | Linux) ;;
    *)
        say "This removes $app_name from macOS and Linux. On Windows, use uninstall.ps1."
        exit 1
        ;;
esac

program="$(find_program)"
if [[ -n "$program" ]]; then
    if $has_uninstall_command; then
        uninstall_with "$program" "$@"
        status=$?
    else
        remove_program "$program"
        status=$?
        ((status == 0)) && leftovers
    fi
    ((status == 0)) && remove_path_lines
    exit "$status"
fi
say "$app_name isn't installed."
remove_path_lines
leftovers
forget_receipt
