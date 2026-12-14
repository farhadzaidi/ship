# ship

A release toolkit for downloadable programs: command-line tools and desktop apps that people
install on macOS, Windows, and Linux. It isn't for websites or hosted services.

## What's included

- **A skill for coding agents** ([`skill/ship`](skill/ship/SKILL.md)) that guides a project
  through its release: where to ship (GitHub Releases, Homebrew, install scripts, Linux
  packages, installers, a download site), a readiness audit with the repository's files
  (license, privacy policy, CLA, contributing and agent notes), signing and notarization with
  secrets set straight from a password manager, install and uninstall design, and testing
  before release day. Optional phases, offered up front, cover a code-quality review, the
  README and docs, a download site, and testing in virtual machines. It asks rather than
  assumes, and works with any agent that reads `SKILL.md` skills, such as Claude Code and
  Codex.
- **A reusable GitHub Actions release pipeline** ([`release.yml`](.github/workflows/release.yml)),
  so projects don't each carry their own. One run sets the version, builds every platform,
  packages, signs and notarizes, and only when everything passed commits the version, tags
  it, and drafts the release with checksums and build provenance.
- **Workflows for after the release**: [`publish-homebrew.yml`](.github/workflows/publish-homebrew.yml)
  updates a Homebrew cask or formula, and [`pages.yml`](.github/workflows/pages.yml)
  deploys a download page.
- **Composite actions** in [`actions/`](actions/), each usable on its own:

  | Area | Actions |
  |---|---|
  | Version | `version` (bump, check, and write the version in every file that holds it) |
  | macOS | `macos-signing` and `macos-signing-cleanup` (identities), `macos-sign` (an app, inside out), `notarize`, `package-dmg`, `package-pkg` |
  | Windows | `package-msi` (WiX), `package-nsis`, `sign-windows` (a hook for your signing service) |
  | Linux | `package-linux` (.deb, .rpm, and .tar.gz from one nfpm config) |
  | Any | `package-archive`, `setup-tools`, `set-env`, `check-files`, `checksums`, `render-template`, `push-commit` (push with rebase and retry) |

- **Templates** in [`templates/`](templates/): callers, installer definitions, install and
  uninstall scripts (which put the command on PATH), Homebrew formulas, a download page, and
  repository files (privacy policy, CLA with its workflow, CONTRIBUTING, AGENTS.md).

A project keeps only what's its own: the command that compiles it, its config files and
images (property lists, installer definitions, desktop entries, branding), its install and
uninstall scripts, and its tests.

## Using the release workflow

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
    # A full commit SHA of ship, with its release tag as a comment (see Versions below).
    uses: farhadzaidi/ship/.github/workflows/release.yml@<commit SHA> # v1.0.0
    permissions: { contents: write, id-token: write, attestations: write }
    # Only the secrets release.yml declares, and only those the project uses.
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
        packaging/macos/Info.plist
      build-matrix: |
        [
          {"name": "macos-universal", "runner": "macos-15",
           "rust-targets": ["aarch64-apple-darwin", "x86_64-apple-darwin"],
           "build": "tools/macos/bundle.sh --universal",
           "app": "dist/MyApp.app",
           "dmg": {"output": "MyApp-{version}-macos-universal.dmg", "background": "packaging/macos/dmg.tiff"},
           "pkg": {"output": "MyApp-{version}-macos-universal.pkg", "identifier": "com.example.myapp.pkg"}},
          {"name": "windows-x64", "runner": "windows-latest", "rust": "stable",
           "build": "cargo build --release --locked",
           "msi": {"source": "packaging/windows/app.wxs", "output": "MyApp-{version}-windows-x64.msi",
                   "defines": {"BinDir": "${GITHUB_WORKSPACE}\\target\\release"}}},
          {"name": "linux-x86_64", "runner": "ubuntu-22.04", "rust": "stable",
           "build": "cargo build --release --locked",
           "linux": {"config": "packaging/linux/nfpm.yaml"}}
        ]
      expected-files: |
        MyApp-{version}-macos-universal.dmg
        MyApp-{version}-macos-universal.pkg
        MyApp-{version}-windows-x64.msi
        my-app_{version}_amd64.deb
        my-app-{version}-1.x86_64.rpm
        my-app-{version}-linux-x86_64.tar.gz
```

Run it from the Actions tab. A dry run builds and packages everything with the next version
and leaves the files as the run's artifacts, changing nothing in the repository. Every input
and matrix field is in the skill's [pipeline reference](skill/ship/references/pipeline.md);
complete callers are in [`templates/workflows/`](templates/workflows/).

The release commit and tag are pushed, and the release created, with the workflow's token,
so a protected default branch must let GitHub Actions bypass its rules, or the caller passes
a `RELEASE_TOKEN` secret that may push. That token also matters with `draft: false`: a
release created with the workflow's own token starts no other workflows, so Homebrew
publishing only follows on its own when the release is created with `RELEASE_TOKEN` or
published by hand from a draft (the default); the pipeline reference shows how to chain it
otherwise. ship's workflows find their own actions at the same commit through the job's OIDC
token, which is why they need `id-token: write` (or `ship-repository` and `ship-ref` set,
for pull requests from forks, which get no token).

## Installing the skill

Clone ship once and link the skill into your agent's skills folder:

```sh
git clone https://github.com/farhadzaidi/ship.git ~/src/ship

# Claude Code
ln -s ~/src/ship/skill/ship ~/.claude/skills/ship

# Codex
ln -s ~/src/ship/skill/ship ~/.agents/skills/ship
```

Other agents that read `SKILL.md` skills take the same folder; for one that reads only
`AGENTS.md`, point it at `skill/ship/SKILL.md`. Then ask the agent to get a project ready to
release. The skill finds ship's templates through the link.

## Versions

Pin ship to a full commit SHA, with the release tag as a comment, rather than a tag that can
move; Dependabot and Renovate update both together:

```sh
gh api repos/farhadzaidi/ship/commits/v1.0.0 --jq .sha
```

Pass each workflow only the secrets it declares, by name, rather than `secrets: inherit`. A
fork works the same way with its own name in place of `farhadzaidi/ship`. Every action ship
itself uses is pinned to a commit the same way.

## Checking ship

```sh
tests/lint.sh       # actionlint (downloaded and checksum-verified into .ship-local/), shellcheck, templates
tests/actions.sh    # the actions' scripts; the PowerShell parts run where pwsh is installed
```

CI ([`check.yml`](.github/workflows/check.yml)) runs both, then the macOS actions and a dry
run of the release workflow on every kind of runner, installing what it built.

## License

[MIT](LICENSE)
