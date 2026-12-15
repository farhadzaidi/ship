# ship

Release a command-line tool or desktop app for macOS, Windows, and Linux from one GitHub Actions run.

[Get started](#get-started-with-the-skill) · [Use the workflows](#or-use-the-workflows-directly) · [Pipeline reference](skill/ship/references/pipeline.md) · [Templates](templates/) · [Report a bug](https://github.com/farhadzaidi/ship/issues)

## What it is

ship is a release toolkit for downloadable programs: tools and apps that people install on
their own computer. It isn't for websites or hosted services.

It has two parts, and you can use either one:

- **A skill for coding agents.** It walks your project through its first release and keeps
  later ones the same. It asks rather than assumes.
- **Reusable GitHub Actions workflows.** Your project calls them instead of keeping its own
  release pipeline.

Your project keeps only what's its own:

- the command that builds it,
- its config files and images (property lists, installer definitions, desktop entries,
  branding),
- its install and uninstall scripts,
- its tests.

Everything else (tool setup, versioning, packaging, signing, checksums, the release) comes
from ship.

## How a release goes

You start a release by hand from your repository's Actions tab. You pick a version bump
(patch, minor, major) or type an exact version. Then one run does this:

1. **Version.** It checks that every file holding the version agrees, and works out the
   next one.
2. **Build.** Every platform builds from the same commit. ship packages the results: a dmg
   and pkg on macOS, an MSI or setup program on Windows, .deb, .rpm, and .tar.gz on Linux,
   or plain archives. It signs and notarizes the macOS files.
3. **Release.** Only when every build passed, it commits the new version, tags it, and
   drafts a GitHub release. The draft carries the files, a `SHA256SUMS` file, and build
   provenance.

You read the draft and publish it, or tell the agent to. Publishing can then update your
Homebrew tap.

A **dry run** builds and packages everything with the next version, and changes nothing
in your repository. The packages are left on the run for you to download and try. Always do a dry
run first.

## Get started with the skill

The skill works with any coding agent that reads `SKILL.md` skills, such as Claude Code and
Codex.

Clone ship once:

```sh
git clone https://github.com/farhadzaidi/ship.git ~/src/ship
```

Link the skill into your agent's skills folder. For Claude Code:

```sh
ln -s ~/src/ship/skill/ship ~/.claude/skills/ship
```

For Codex:

```sh
ln -s ~/src/ship/skill/ship ~/.agents/skills/ship
```

Other agents that read `SKILL.md` skills take the same folder. For an agent that reads only
`AGENTS.md`, point it at `skill/ship/SKILL.md`.

The link follows your clone, so the skill finds ship's templates through it, and updating
is one command:

```sh
git -C ~/src/ship pull
```

Then, in your project, ask the agent to get it ready to release. It goes through these steps
one at a time, and checks with you before changing anything:

- **Where to ship**: GitHub Releases, Homebrew, install scripts, Linux packages, installers,
  a download site.
- **A readiness check** of the repository, and the files it should have: license,
  third-party notices, privacy policy, CLA, contributing and agent notes.
- **The release pipeline**: a short caller of ship's workflow, then a dry run.
- **Signing and notarization**, with secrets set straight from your password manager.
- **Install and uninstall**: how people get the program and remove it again.
- **Testing** before release day.

Some steps are optional, and the agent offers them up front: a code-quality review, the
README and docs, a download site, and testing the dry run on test machines.

The skill's [references](skill/ship/references/) are ship's docs. Each covers one step in
depth.

## Or use the workflows directly

You can call ship's workflows without the skill. Add a caller like this to your project:

```yaml
# .github/workflows/release.yml
name: Release
on:
  workflow_dispatch:
    inputs:
      bump: { type: choice, options: [patch, minor, major, none], default: patch }
      version: { description: Exact version (overrides bump), type: string, default: "" }
      dry-run: { type: boolean, default: true }

jobs:
  release:
    # A full commit SHA of ship, with its release tag as a comment (see Versions).
    uses: farhadzaidi/ship/.github/workflows/release.yml@<commit SHA> # v1.1.0
    permissions: { contents: write, id-token: write, attestations: write }
    # Only the secrets release.yml declares, and only those you use.
    secrets:
      MACOS_CERTIFICATE_P12: ${{ secrets.MACOS_CERTIFICATE_P12 }}
      MACOS_CERTIFICATE_PASSWORD: ${{ secrets.MACOS_CERTIFICATE_PASSWORD }}
      APPLE_TEAM_ID: ${{ secrets.APPLE_TEAM_ID }}
      APP_STORE_CONNECT_KEY_ID: ${{ secrets.APP_STORE_CONNECT_KEY_ID }}
      APP_STORE_CONNECT_ISSUER_ID: ${{ secrets.APP_STORE_CONNECT_ISSUER_ID }}
      APP_STORE_CONNECT_KEY_P8: ${{ secrets.APP_STORE_CONNECT_KEY_P8 }}
    with:
      app-name: My App
      bump: ${{ inputs.bump }}
      version: ${{ inputs.version }}
      dry-run: ${{ inputs.dry-run }}
      version-files: |
        Cargo.toml
        Cargo.lock
      build-matrix: |
        [
          {"name": "macos-arm64", "runner": "macos-15", "rust": "stable",
           "build": "tools/macos/bundle.sh", "app": "dist/MyApp.app",
           "dmg": {"output": "MyApp-{version}-macos-arm64.dmg"}},
          {"name": "windows-x64", "runner": "windows-latest", "rust": "stable",
           "build": "cargo build --release --locked",
           "msi": {"source": "packaging/windows/app.wxs", "output": "MyApp-{version}-windows-x64.msi"}},
          {"name": "linux-x86_64", "runner": "ubuntu-22.04", "rust": "stable",
           "build": "cargo build --release --locked",
           "linux": {"config": "packaging/linux/nfpm.yaml"}}
        ]
      expected-files: |
        MyApp-{version}-macos-arm64.dmg
        MyApp-{version}-windows-x64.msi
        my-app_{version}_amd64.deb
        my-app-{version}-1.x86_64.rpm
        my-app-{version}-linux-x86_64.tar.gz
```

Then run it from the Actions tab:

1. Leave **dry-run** ticked. Check the packages the run leaves behind.
2. Run it again with dry-run unticked. It commits "Release X.Y.Z", tags `vX.Y.Z`, and
   drafts the release.
3. Read the draft and publish it.

Complete callers, for a desktop app and for a command-line tool, are in
[`templates/workflows/`](templates/workflows/). Every input and build field is in the
[pipeline reference](skill/ship/references/pipeline.md).

### Three things to know

**Protected branches.** The release commit and tag are pushed, and the release is created,
with the workflow's own token. If your default branch is protected, either let GitHub
Actions bypass its rules, or pass a `RELEASE_TOKEN` secret that is allowed to push.

**What starts Homebrew.** A release made with the workflow's own token starts no other
workflows. With drafts (the default) that doesn't matter: publishing the draft by hand
starts them. With `draft: false`, the Homebrew workflow only follows on its own when you
pass `RELEASE_TOKEN`. Otherwise, chain it from your caller, as the
[pipeline reference](skill/ship/references/pipeline.md#3-the-release-workflow) shows.

**Why `id-token: write`.** ship's workflows find their own actions, at the same commit,
through the job's OIDC token. Pull requests from forks get no token, so a run for one must
set `ship-repository` and `ship-ref` instead.

## What's included

**Workflows** in [`.github/workflows/`](.github/workflows/):

- [`release.yml`](.github/workflows/release.yml) builds, packages, signs, and releases, as
  described above.
- [`publish-homebrew.yml`](.github/workflows/publish-homebrew.yml) updates a Homebrew cask
  or formula after a release.
- [`pages.yml`](.github/workflows/pages.yml) deploys a download page.

**Composite actions** in [`actions/`](actions/). The workflows use them, and each works on
its own in your own jobs:

<div align="center">

| Area | Actions |
|---|---|
| Version | `version` (bump, check, and write the version in every file that holds it) |
| macOS | `macos-signing` and `macos-signing-cleanup` (identities), `macos-sign` (an app, inside out), `notarize`, `package-dmg`, `package-pkg` |
| Windows | `package-msi` (WiX), `package-nsis`, `sign-windows` (a hook for your signing service) |
| Linux | `package-linux` (.deb, .rpm, and .tar.gz from one nfpm config) |
| Any | `package-archive`, `setup-tools`, `set-env`, `check-files`, `checksums`, `render-template`, `push-commit` (push with rebase and retry) |

</div>

**Templates** in [`templates/`](templates/), to copy and fill in:

- callers of ship's workflows,
- installer definitions,
- install and uninstall scripts, which put the command on PATH,
- Homebrew formulas and casks,
- a download page,
- repository files: privacy policy, CLA with its workflow, CONTRIBUTING, and AGENTS.md,
- a cargo-about config for a Rust project's third-party notices.

## Versions

Pin ship to a full commit SHA, with the release tag as a comment. A tag can move; a commit
can't. Dependabot and Renovate update the SHA and the comment together.

To find the commit for a release:

```sh
gh api repos/farhadzaidi/ship/commits/v1.0.0 --jq .sha
```

Pass each workflow only the secrets it declares, by name. Don't use `secrets: inherit`,
which hands over every secret in your repository.

To use a fork, put its name in place of `farhadzaidi/ship`. Everything else works the same.

ship pins every action it uses itself the same way.

## Checking ship

Two scripts check ship itself. Run them from anywhere in the clone.

Lint the workflows, scripts, and templates. This runs actionlint (downloaded and
checksum-verified into `.ship-local/`), shellcheck, and a template check:

```sh
tests/lint.sh
```

Test the actions' scripts. The PowerShell parts run where `pwsh` is installed:

```sh
tests/actions.sh
```

CI ([`check.yml`](.github/workflows/check.yml)) runs both. Then it tests the macOS actions,
and dry-runs the release workflow on macOS, Windows, and Linux runners, installing what it
built.

## License

ship is released under the [MIT License](LICENSE).
