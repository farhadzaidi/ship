# Phase 7: Installers

Simple and clean: light branding, no extra pages, no choices the user doesn't need. ship
builds every installer from the project's config; the project keeps only that config and its
pictures. The release matrix fields are in [pipeline.md](pipeline.md); each is also a
composite action for a project's own workflow.

A command-line tool ships none of the installers here: only its archives (below), and
.deb/.rpm if the owner asks ([intake.md](intake.md#channels-and-trade-offs)).

Settle first: which installers ship (from Phase 1), brand colours and an icon (chosen as
[site.md](site.md#the-icon) describes), and whether the user wants background pictures at
all.

## Who makes it, and where it lives: the same on every channel

Every package and installer carries a little metadata that stores, package managers, and
system settings show. Fill all of it while writing each config, from the intake's answers,
without asking again: one developer name (`{{DEVELOPER_NAME}}`), one homepage (`{{HOMEPAGE}}`,
the download page as soon as one is planned, else the repository), one summary (`{{SHORT_DESCRIPTION}}`).

| Channel | Fields | Shown in |
|---|---|---|
| Linux .deb / .rpm (`nfpm.yaml`) | `maintainer`, `vendor`, `homepage`, `description` | `apt show`, `dnf info`, package tools |
| Linux AppStream (`<app-id>.metainfo.xml`) | name, summary, developer, description, homepage, screenshots, license | Discover and GNOME Software, for the installed app |
| macOS app (`Info.plist`) | `NSHumanReadableCopyright` (`© <year> <developer>`), `LSApplicationCategoryType` (such as `public.app-category.productivity`) | Finder's Get Info, Launchpad's categories; Tauri sets them from `bundle.copyright` and `bundle.category` |
| Windows MSI (`.wxs`) | `Manufacturer`, `ARPURLINFOABOUT`, `ARPHELPLINK` | Settings → Apps |
| Windows setup program (`.nsi`) | uninstall key's `Publisher`, `URLInfoAbout`; `VIAddVersionKey` `CompanyName`, `LegalCopyright` | Settings → Apps, the file's properties |
| Homebrew (`cask.rb` / `formula.rb`) | `name`, `desc`, `homepage` | `brew info` |

What no field changes, so don't chase it:

- **KDE Discover opening a package file** shows "Unknown author" and a name cut from the file
  name at its first dot, for every .deb or .rpm: its code for a local file has no author.
  The AppStream metadata shows once the app is installed.
- **Unsigned Windows installers** show "Unknown publisher" in SmartScreen and the
  administrator prompt; only signing changes that ([signing.md](signing.md)).

## macOS disk image: drag to Applications (`dmg`)

ship's `package-dmg` lays out the window with dmgbuild: the app and an Applications link
side by side, no toolbar or sidebar, over an optional background:

```json
"dmg": {"output": "App-{version}-macos-universal.dmg",
        "background": "packaging/macos/dmg/background.tiff", "icon": "assets/icon/app.icns",
        "window-size": "640x360", "app-position": "170,165", "applications-position": "470,165"}
```

- `window-size` is the content area, which the background should match; the title bar is
  added. Icon size 128 and text size 13 by default.
- Background at 1x and 2x: a `.tiff` holding both (`tiffutil -cathidpicheck bg.png
  bg@2x.png -out bg.tiff`), or `background.png` with `background@2x.png` beside it. Keep it
  subtle, an arrow at most.
- For a layout the fields don't cover, the project's own dmgbuild settings file
  (`$SHIP_ROOT/templates/macos/dmgbuild-settings.py`) goes in `settings`, with `defines`.
- ship signs the image with the Developer ID Application identity and notarizes and staples
  it, after the app inside was notarized and stapled, so the app opens offline once copied
  out. It retries dmgbuild when hdiutil reports "Resource busy".

## macOS installer package: always /Applications (`pkg`)

ship's `package-pkg` runs pkgbuild and productbuild. From inputs it makes a product
definition with no location or customize choice, the root volume only, the app's minimum
macOS and architectures, and a component that isn't relocatable (so it installs into
/Applications rather than over a stray copy macOS found elsewhere, such as in Downloads) or
version-checked (so installing an older version works):

```json
"pkg": {"output": "App-{version}-macos-universal.pkg", "identifier": "com.example.app.pkg",
        "background": "packaging/macos/installer/background.tiff",
        "background-dark": "packaging/macos/installer/background-dark.tiff",
        "welcome": "packaging/macos/installer/welcome.html",
        "conclusion": "packaging/macos/installer/conclusion.html",
        "scripts": "packaging/macos/installer/scripts"}
```

- **Light branding**: backgrounds for light and dark mode (620×418 points, shown at the
  bottom left), a sentence or two of welcome and conclusion. No license page by default
  (see "Showing the license" below).
- **Scripts**: optional `preinstall` and `postinstall` to stop and restart a running app;
  keep them forgiving (never fail the install).
- The receipt (`pkgutil --pkgs`) is named by `identifier`; the app's uninstall forgets it.
- A project with its own product definition (`$SHIP_ROOT/templates/macos/Distribution.xml`)
  gives `distribution`, `component-plist`, and `resources`; ship fills its `@PACKAGE_ID@`,
  `@VERSION@`, `@MINIMUM_SYSTEM_VERSION@`, `@HOST_ARCHITECTURES@`, `@COMPONENT@`, `@TITLE@`,
  and `@INSTALL_LOCATION@`.
- ship signs it with the Developer ID Installer identity and notarizes and staples it; an
  unsigned package can't be notarized.

## Showing the license

Whether an installer shows the license depends on what kind of license it is:

- **An open source license** (GPL, MIT, Apache-2.0 and the like) doesn't have to be accepted
  to use the program, so an installer shouldn't ask anyone to agree to it. On Windows, the MSI
  and the setup program can show it **for information**, on a page with **Next**, not "I
  accept" and no checkbox; a GPL program often does, and it's good form. Generate the page's
  text from the repository's `LICENSE` at build time (WiX's license dialog wants RTF), so it
  can't drift.
- **macOS has no informational license step**: a `.pkg`'s license step and a disk image's
  license agreement both force Agree / Disagree, which wrongly suggests the license must be
  accepted. Leave them out, and let the app carry `LICENSE` (and `NOTICE`) instead.
- **A license that must be accepted** (an EULA, commercial terms) is the case for an "I
  accept" page, on every installer that has one.
- Either way, the license files ship beside the program in every package, and a short About
  in the app (the license's name and a link) is where people look for it.

## Windows MSI (`msi`, WiX 5)

The project keeps its `.wxs` (`$SHIP_ROOT/templates/windows/wix-ui.wxs` has the branding);
ship installs WiX and the extensions and runs `wix build`, defining `Version` and `Arch`:

```json
"msi": {"source": "packaging/windows/app.wxs", "output": "App-{version}-windows-{arch}.msi",
        "extensions": ["WixToolset.UI.wixext", "WixToolset.Util.wixext"],
        "defines": {"BinDir": "${GITHUB_WORKSPACE}\\target\\release", "Root": "${GITHUB_WORKSPACE}"}}
```

- `WixUIBannerBmp` 493×58 and `WixUIDialogBmp` 493×312 bitmaps; `ARPPRODUCTICON` so Settings →
  Apps shows the icon; `ARPNOMODIFY`, `ARPNOREPAIR`.
- A minimal dialog set: welcome, an informational license page if the project shows one
  (see "Showing the license"), progress, finish.
- Per-user install (`Scope="perUser"`, `%LOCALAPPDATA%\Programs\App`) needs no admin rights.
- A fixed `UpgradeCode` forever, and `MajorUpgrade`, so new versions replace old ones.
- A custom action that runs a PowerShell script takes it as a define:
  `"StopApp": "powershell-encoded:packaging/windows/stop-app.ps1"`, used as
  `powershell.exe -EncodedCommand $(var.StopApp)`.

## Windows setup program (`nsis`)

The project keeps its `.nsi` (`$SHIP_ROOT/templates/windows/nsis-branding.nsh` has the
branding and pages) with `OutFile "${OUTFILE}"`; ship installs NSIS when missing and runs
makensis with `VERSION`, `VERSION_NUMBERS` (numbers only, for `VIProductVersion`), `ARCH`,
`OUTFILE`, and the project's defines:

```json
"nsis": {"script": "packaging/windows/app.nsi", "output": "App-{version}-windows-{arch}-setup.exe",
         "defines": {"BINDIR": "${GITHUB_WORKSPACE}\\target\\release", "ROOT": "${GITHUB_WORKSPACE}"}}
```

- `MUI_ICON` / `MUI_UNICON`; `MUI_WELCOMEFINISHPAGE_BITMAP` 164×314; `MUI_HEADERIMAGE_BITMAP`
  150×57.
- Pages: welcome, install files, finish (with "Open App"). No directory page for per-user
  installs.
- `RequestExecutionLevel user`; the uninstall entry under HKCU, with `InstallLocation` and
  `QuietUninstallString`.

Unsigned installers trigger SmartScreen; the `windows-sign` hook is in [signing.md](signing.md).

## Linux (`linux`)

One [nfpm](https://nfpm.goreleaser.com) config (`$SHIP_ROOT/templates/linux/nfpm.yaml`)
makes the .deb and the .rpm, and ship packs the .deb's files as the .tar.gz under one top
folder, for `~/.local` or anywhere else:

```json
"linux": {"config": "packaging/linux/nfpm.yaml"}
```

- The tree as under `/usr`: the program in `usr/bin`, the desktop entry in
  `usr/share/applications/<app-id>.desktop`, the AppStream metadata in
  `usr/share/metainfo/<app-id>.metainfo.xml` (`$SHIP_ROOT/templates/linux/app.metainfo.xml`),
  icons under `usr/share/icons/hicolor/{scalable,256x256}/apps/`, the license and
  third-party notices under `usr/share/licenses/<package>/`. An uninstall that removes a tarball's files by name needs
  every one of them, the metadata included.
- Check the AppStream file with `appstreamcli validate --no-net`. Older appstreamcli
  releases (Ubuntu 24.04's 1.0.2) have older SPDX lists and may call a newer license ID,
  such as `FSL-1.1-ALv2`, unknown; that warning can't be overridden, so a check run there
  should tolerate exactly that line and fail on anything else.
- Runtime dependencies with each family's names (`depends`, and `overrides.rpm.depends`).
  nfpm doesn't add the shared-library requirements rpmbuild would; list what matters.
- xz compression for the .deb (`deb.compression: xz`), which older Debian unpacks.
- File names default to the distributions' conventions: `name_1.2.3_amd64.deb`,
  `name-1.2.3-1.x86_64.rpm`, `name-1.2.3-linux-x86_64.tar.gz`.
- Pick a package name that isn't taken in Debian, Fedora, and Arch.
- Build on an older runner (`ubuntu-22.04`) for a lower glibc floor.
- Packages don't start the app at login; that's the app's own setting.

## Command-line archives (`archive`)

```json
"archive": {"output": "tool-{version}-{platform}.tar.gz",
            "files": ["target/release/tool", "README.md", "LICENSE", "THIRD-PARTY-NOTICES.md"]}
```

`.zip` for Windows. Files go under one top folder named like the archive unless
`top-folder` is false; `path=>name` renames one.
