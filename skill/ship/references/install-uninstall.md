# Phase 6: Install and uninstall design

Ask first: does the app already have an `uninstall` command, and does it need one (below)?
For a GUI app, which of the command-line basics below does it have? Where do its settings,
state, logs, and caches live on each platform? What does it change outside its own files
(login items, services, extensions, PATH)? Does it need per-user setup once installed, and
does it have a command for it? Which install kinds were chosen in Phase 1?

## Rules

- **Discuss any new CLI flag or command with the user first.** Propose the name, what it
  does, and its output; add it only after an OK.
- **No test-only flags in public interfaces.** Tests point the scripts at a local copy of
  the releases through an environment variable (for example `APP_RELEASES_URL`), not a flag.

## A GUI app's command line

Every GUI app is an executable, so it's a command whether or not anyone designs a CLI: on
Linux it's installed into `/usr/bin` and the `.desktop` entry just runs it; on macOS it's
inside the `.app`; on Windows it's the `.exe`. For a GUI, especially one with a background
service, keep the command line to what the system needs rather than designing a
user-facing CLI:

- `--background` (or `--hidden`) if it starts at login, so the login item starts it without
  opening the window.
- `--version`, for bug reports and install scripts.
- **Single instance**: a second launch brings up the running app's window instead of
  starting another copy.
- An `uninstall` subcommand **only** if the app changes things outside its own files that a
  package manager can't undo (login items, desktop or shell extensions, keyboard or system
  configuration); installers, uninstall scripts, and an in-app Uninstall button then all
  call that one entry point. Skip it for self-contained apps.
- **Unknown arguments are refused** with a short message and a non-zero exit, so a typo
  never silently starts the app.

Anything beyond that (commands people type to control or script the app) is a product
decision; add it only when it's genuinely useful, after discussing it with the user. Check
the app implements what applies before the installers depend on it.

## Uninstalling: one source of truth

When the app changes things outside its own files (see above), its own `uninstall` command
is the single place that knows how to undo the app:

- It asks once (or takes `--yes`), quits the running app gracefully, undoes what the app
  changed (login items, services, extensions), deletes its state, logs, and caches, and
  finally removes the program itself the way it was installed (for example by running
  `brew uninstall`, the platform uninstaller, or the package manager), so the user never
  runs a second command. It tells how from its own resolved path (Homebrew's Cellar, the
  install script's folder); a copy anywhere else it didn't put there, it names for the
  user to delete.
- **Windows can't delete a running program**: rename it aside (allowed while it runs),
  and start a hidden PowerShell that waits for the process to exit and removes the folder,
  falling back to deletion at the next restart (`MoveFileEx` with
  `MOVEFILE_DELAY_UNTIL_REBOOT`).
- **Settings are kept by default.** `--delete-settings` deletes them too.
- **Wrappers call it, never duplicate it:**
  - `uninstall.sh` / `uninstall.ps1` (attached to releases) find the installed program and
    run `<app> uninstall`, passing `--delete-settings` and `--yes` through. Only when no
    program is found do they offer to delete known leftover folders (settings kept unless
    asked).
  - For GUIs, an in-app "Uninstall…" button runs the same command.
- **Native uninstalls do their standard thing and never call back into the app:**
  `brew uninstall` removes the app; Settings → Apps runs the MSI/NSIS uninstaller, which
  removes the program; `apt remove` / `dnf remove` remove the package. They don't run the
  app's uninstall. Reasons: Homebrew runs a cask's `uninstall` stanza on upgrades and
  reinstalls too; uninstallers run in contexts (elevated, non-interactive) where the app's
  own flow doesn't fit; and two paths that both clean up drift apart.
  - A cask can still list leftover settings under `zap trash:`, which only
    `brew uninstall --zap` deletes.
  - If the app is running, native uninstallers may quit it (`quit:` in a cask; NSIS/WiX
    close-application) but do nothing else app-specific.

A self-contained program (most command-line tools) needs no `uninstall` command: the
package manager removes it, and the uninstall scripts delete a copy the install script put
in place (`has_uninstall_command=false`, `$HasUninstallCommand = $false`).

Templates: `$SHIP_ROOT/templates/uninstall/uninstall.sh` and `uninstall.ps1`.

## Install scripts

Published with every release, so these always fetch the latest:

```sh
curl -fsSL https://github.com/owner/app/releases/latest/download/install.sh | sh
```
```powershell
irm https://github.com/owner/app/releases/latest/download/install.ps1 | iex
```

They must:
- **Detect OS and architecture** (on Windows, the native architecture from the registry,
  since an emulated PowerShell misreports it), and check minimum OS / glibc versions.
- **Use the latest release**: download `SHA256SUMS` from `releases/latest/download/` and
  read the version from a versioned file name in it.
- **Verify the checksum** of every download against `SHA256SUMS`; refuse on mismatch.
- **Upgrade the same install kind**: detect how the app is installed (.pkg vs disk image
  copy; .deb vs .rpm vs tarball; MSI vs setup.exe) and update it that way. Refuse to mix
  kinds; tell the user how to switch.
- **Defer to Homebrew**: if the app came from a cask or formula, say
  `brew upgrade` and stop, before anything asks for a password.
- Say when it's already up to date, or when the installed version is newer.
- Ask for `sudo` only when needed, say why first, never run as root.
- Be POSIX `sh` (piped to `sh`), with everything inside functions and `main "$@"` on the
  last line, so a truncated download runs nothing. The PowerShell script runs inside one
  script block and never calls `exit` (it would close the window).
- Keep options few: for example `--no-open`, and one flag per alternative install kind.
- **Put the command on PATH** (below).
- **Finish the setup**: run the program's own setup command, if it has one (below).

## The command on PATH

Especially for a command-line tool, the installed command must be runnable by name in a
new terminal:

- **macOS and Linux**: a copy the script puts in place goes user-level into
  `~/.local/bin` by default, or `/usr/local/bin` with `--system` (asking for sudo, saying
  why). Packages put it in `/usr/bin` already. Afterwards, check whether the folder is on
  `PATH`. If not, **ask** before changing anything (never silently; `--no-modify-path`
  skips the question) and add one clearly marked, idempotent line to the startup file of
  the user's shell, from `$SHELL`: bash → `~/.bashrc` (and `~/.bash_profile` on macOS when
  it exists), zsh → `${ZDOTDIR:-$HOME}/.zshrc`, fish → a
  `~/.config/fish/conf.d/<tool>.fish` with `fish_add_path`, anything else → `~/.profile`.
  Say what was added, and "open a new terminal, or run: `export PATH=…`". When the user
  declines, or there's no terminal to ask in (piped with no TTY), print the exact line to
  add. The uninstall script removes exactly that marked line.
- **Windows**: add the install folder to the **user** Path (no administrator needed),
  without duplicates, keeping other entries unexpanded, then broadcast the settings change
  so new terminals see it, and tell the user to open a new terminal. The uninstall script
  takes it off again. For MSI and NSIS installers whose command is meant to be typed, the
  installer can do it instead: WiX's `<Environment Name="PATH" Value="[INSTALLFOLDER]"
  Part="last" Action="set" System="no" />`, or NSIS's EnVar plugin (or a registry write to
  `HKCU\Environment` followed by the same broadcast).
- **GUI apps**: a command on PATH is optional, useful when the app has commands people may
  type (`--version`, `uninstall`). On macOS, the options are the Homebrew cask's `binary`
  stanza, or a .pkg `postinstall` that links the command into `/usr/local/bin` (and the
  uninstall that removes the link).

The templates do all of this: `install.sh` (`ensure_on_path`, `path_marker`), and
`install.ps1` with `$AddToPath` (and `$ZipFile` for a tool shipped as a .zip).

Templates: `$SHIP_ROOT/templates/install/install.sh` and `install.ps1`. Fill the
configuration block at the top; adjust the per-kind install functions.

Attach them to releases with `release.yml`'s `extra-files`, and list them in
`expected-files`.

## Setup as part of installing

Installing should be the whole setup wherever the channel allows: once it's done, the
program works without a second step. When it needs per-user setup (its config, a hook into
the user's shell or another tool), the program owns that in a command of its own
(`<tool> install`, discussed with the user like any new command), and every channel that
can runs it:

- **The install script** runs it as its last step, as the user, with their environment.
- **A desktop app** can do it on first launch, so every channel gets it.
- **Homebrew can't do a per-user setup cleanly**, for a formula or a cask: a formula's
  install steps are sandboxed, with no home folder; a cask's `postflight` blocks are
  deprecated (warned on, rejected in official taps) and their `postflight_steps`
  replacements are sandboxed too; `installer script:` runs before the `binary` link exists,
  in Homebrew's stripped environment (the user's PATH and variables such as a tool's
  config-folder override are lost); and every upgrade reruns the uninstall directives,
  then the install. So a command-line tool that needs setup gets a plain formula with one
  caveat ("run `<tool> install`"), and the install script leads wherever the install is
  described.

The setup command stays for Homebrew users, for repair, and for builds from source.

## Testing

Run the scripts against a local mirror laid out like GitHub's release URLs (serve a folder
with `python3 -m http.server` and set `APP_RELEASES_URL`) inside a VM or container, never on
the user's machine. Cover fresh install, upgrade, already current, wrong install kind,
checksum mismatch, and uninstall with and without `--delete-settings`.
