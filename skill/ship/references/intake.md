# Phase 1: Intake

Goal: a short plan the user approves. Ask in small batches; offer defaults.

## Questions

1. **What is it?** CLI, desktop GUI, iPhone/mobile app, library, or a mix (for example a
   GUI with a CLI inside).
2. **Which platforms and architectures?**
   - macOS: universal (arm64 + x86_64) or arm64 only. Minimum macOS version.
   - Windows: x64, arm64. Minimum Windows version.
   - Linux: x86_64, aarch64. Which glibc floor (building on an older Ubuntu runner, such as
     22.04, lets binaries run on more distributions).
3. **Which channels?** See the table below. GitHub Releases is the default and the base for
   the rest.
4. **Signing?** macOS Developer ID + notarization (needs a paid Apple Developer membership);
   Windows code signing (optional, costs money); none.
5. **Names.** App display name, bundle/app ID (reverse DNS, such as `io.github.owner.app`),
   package name for Linux (check it isn't taken in the distributions), release file names,
   and a one-line summary of at most 80 characters (`brew audit` fails a longer `desc`).
6. **Where settings live**, and whether the app has its own `uninstall` command yet (and
   needs one).
7. **For a GUI app, its command line**: `--background` if it starts at login, `--version`,
   single instance, `uninstall` only if it changes things outside its own files, and
   refusing unknown arguments. Note which are missing;
   [install-uninstall.md](install-uninstall.md#a-gui-apps-command-line) has the details.
8. **Which optional phases?** Offer each with a default by project type, and note the
   answers in the plan:
   - Code quality review ([code-quality.md](code-quality.md)): yes for a project taking
     outside contributions or one that grew quickly; often no for a small tool.
   - Docs ([docs.md](docs.md)): yes when the README predates this plan.
   - Download site ([site.md](site.md)): usually for a GUI app, rarely for a CLI.
   - Verification on test machines ([verification.md](verification.md)): yes for every
     release with installers or install scripts.

## Channels and trade-offs

| Channel | Good for | Cost | Notes |
|---|---|---|---|
| GitHub Releases | Everything | Free | Default. Draft releases from `v*` tags; checksums and provenance attached. |
| Install scripts (`curl … \| sh`, `irm … \| iex`) | CLIs and GUIs | Free | Attached to each release; `releases/latest/download/install.sh` always points at the newest. Verify checksums. |
| Homebrew, own tap | macOS (and Linux for formulae, if the owner wants) | Free | Cask for GUI apps, formula for CLIs. No approval needed. Needs a fine-grained token scoped to the tap. |
| Scoop bucket, own | Windows CLIs | Free | No approval. ship has no Scoop workflow yet; render a manifest like the Homebrew one. |
| npm / PyPI / crates.io / etc. | Libraries and CLIs in that language | Free | Only when the language fits. Stable versions only. |
| Linux packages (.deb, .rpm, .tar.gz) | Linux GUIs and CLIs | Free | Attached to releases. An apt/dnf repository is extra work; skip unless asked. |
| winget, Chocolatey | Windows | Free | **Approval-gated**: every version goes through a review queue. Flag this; many prefer to avoid them. |
| Mac App Store | macOS GUIs | Developer membership | **Opt-in only.** Requires the App Sandbox. Apps that need Accessibility, global input monitoring, or control of other apps generally can't be sandboxed. Review approval for each version. |
| Microsoft Store | Windows GUIs | Free/low | **Opt-in only.** Review approval; MSIX packaging. |
| iOS App Store / TestFlight | iPhone apps | Developer membership | **Opt-in only.** Review approval; outline in [signing.md](signing.md). |

Recommend the smallest set that reaches the user's audience. For a desktop GUI a common set
is: GitHub Releases + install scripts + a Homebrew cask (+ a download site).

**A command-line tool** installs the way other command-line tools do, in this order:

1. **A one-line install script** (`curl … | sh`, `irm … | iex`) that puts the command on
   PATH and finishes any setup ([install-uninstall.md](install-uninstall.md#setup-as-part-of-installing)).
   It leads everywhere the install is described.
2. **A package manager**: a Homebrew **formula** (not a cask), in the same tap as any casks,
   for macOS only unless the owner wants Linux too (Linux users get the install script);
   the language's own registry (crates.io, npm, PyPI, `go install`) only if the audience
   lives there.
3. **Release archives** per OS and architecture on GitHub Releases (ship's `archive`), with
   `SHA256SUMS`, for people installing by hand.
4. **Building from source** for any other system.

No .pkg, .dmg, MSI, or setup program for a CLI; .deb/.rpm only if the owner asks. A
download page is usually unnecessary.
Files fetched with curl, Homebrew, or `irm` don't get the quarantine flag or
Mark-of-the-Web, so Gatekeeper and SmartScreen mostly matter for browser downloads. When
it isn't installed through a package manager, an optional `<tool> update` that reruns the
install script keeps updating simple.

## Release files

Agree on fixed names now; install scripts, the cask, and the download page find files by
name. A pattern that works well:

```
App-{version}-macos-universal.dmg
App-{version}-macos-universal.pkg
App-{version}-windows-x64-setup.exe
App-{version}-windows-x64.msi
app_{version}_amd64.deb
app-{version}-1.x86_64.rpm
app-{version}-linux-x86_64.tar.gz
install.sh  install.ps1  uninstall.sh  uninstall.ps1
SHA256SUMS
```

ship writes `SHA256SUMS` after checking the expected files, so it's never one of them.

## The plan

End with one screen: kind, platforms × architectures, channels, signing, file names, the
optional phases chosen, and what will be skipped. Get an explicit OK before Phase 2.
