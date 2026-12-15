# Phase 4: Release pipeline

The pipeline is ship's reusable `release.yml`. The project keeps a short caller, its build
command, and its own config files; everything generic (tool setup, version bump, packaging,
signing, notarization, checksums, the release) is a ship input or matrix field. Start from
`$SHIP_ROOT/templates/workflows/`:

| Template | For |
|---|---|
| `release-gui.yml` | A desktop app on macOS, Windows, and Linux, with installers and signing |
| `release-cli.yml` | A command-line tool shipped as archives (and optionally Linux packages) |
| `publish-homebrew.yml` | A cask or formula updated on each published release |
| `pages.yml` | A download site |
| `ci.yml` | Checks on push and pull request |

Settle with the user: which platforms build on which runners, the build command for each,
the release file names, and that a dry run comes before the first release (always).

## 1. Version files

List every file that holds the version in `version-files`; the first is the source of
truth, and they must all agree. One line per file, `<path> [<kind>]`:

| Kind | Where the version is |
|---|---|
| `cargo` | `Cargo.toml`: `[workspace.package] version`, else `[package] version` |
| `cargo-lock` | `Cargo.lock`: the workspace's own crates (no `source`) at the current version |
| `toml:<table>.<key>` | A string key of a TOML table, such as `toml:project.version` |
| `json:<field>` | A string field, dotted for nested ones, such as `json:version` or `json:version-name` |
| `plist[:<Key>]` | A property list's `<string>`; without a key, both `CFBundleShortVersionString` and `CFBundleVersion` |
| `regex:<pattern>` | Every match of a Python regular expression whose one group is the version |

Without a kind it follows from the name: `Cargo.toml`, `Cargo.lock`, `pyproject.toml`,
`*.json`, `*.plist`. Rewrites change only the version text. With no version files, the
current version is the newest `<tag-prefix>X.Y.Z` tag and nothing is committed (for
projects that stamp the version at build time from `SHIP_VERSION`).

The same tool runs locally, for a check in the project's own tests or a manual bump:

```sh
python3 "$SHIP_ROOT/actions/version/version.py" --files "$(cat <<'EOF'
Cargo.toml
Cargo.lock
EOF
)" check            # or: current, next --bump minor, set 1.2.0
```

**Pre-releases** (`1.2.0-rc.1`) go to GitHub Releases only, marked as pre-releases, and
work with every package kind. Where a format takes numbers only, ship uses the version's
numbers (`1.2.0`): the plist's `CFBundleShortVersionString` and `CFBundleVersion`, WiX's
`Version`, and NSIS's `VERSION_NUMBERS` (for `VIProductVersion`); release file names keep the
whole version, so `{version}` in `expected-files` matches. Inside the .deb and .rpm, nfpm
writes `1.2.0~rc.1`, which sorts before `1.2.0`. Since a pre-release and its release share
those numbers, an MSI needs `AllowSameVersionUpgrades="yes"` on `MajorUpgrade` to replace the
pre-release with the release.

## 2. CI on push

`ci.yml`: the project's tests and lint on pushes to the default branch and on pull
requests. Platform-specific code is checked on its own runner.

## 3. The release workflow

### How a release runs

The caller is run by hand (workflow_dispatch) with `bump` (patch, minor, major, none), or an
exact `version` such as `1.0.0` for a first release, and `dry-run`:

1. **Version** job: checks the version files agree, works out the next version, refuses a
   tag that exists, and (for a real release) refuses any branch but the default branch or
   `release-branches`. It writes the version into the files and hands the change to the
   other jobs as a patch.
2. **Build** jobs, one per matrix entry, from the same commit with the patch applied (the
   repository is untouched): tools, the project's `build` command, then ship's packaging:
   on macOS sign the app, notarize and staple it, build the dmg and pkg, sign and notarize
   them; on Windows the MSI and NSIS setup program (with the signing hook around them); on
   Linux the .deb, .rpm, and .tar.gz; any archive. Each uploads `<output-dir>/*`.
3. **Release** job, only when every build passed: collects the files and `extra-files`,
   checks `expected-files`, writes `SHA256SUMS`, then commits the version files as
   "Release X.Y.Z", tags `vX.Y.Z`, and pushes both atomically to the branch it ran on, then
   attests provenance and creates the release (a draft by default, notes generated from
   merged pull requests, a pre-release for a version with a suffix).

A **dry run** does all of it, making the commit and tag inside the job only, and pushes,
attests, and releases nothing; the packages and `SHA256SUMS` are the run's artifacts. A
failed run changes nothing in the repository. Rerunning a failed release job after the
push finds its own tag and carries on.

Pushing a tag `v<version>` still works when the caller also triggers on `push: tags`: the
version is the tag's, the version files must already hold it, and nothing is committed.
Prefer the run by hand, which needs no bump by hand.

**Branch protection**: the commit and tag are pushed with the workflow's `GITHUB_TOKEN`,
which a protected branch or tag ruleset refuses unless GitHub Actions may bypass it. Either
allow that, or pass a `RELEASE_TOKEN` secret (a fine-grained token or app token with
Contents: write) that may push.

**What starts the on-release workflows** (Homebrew, and anything else on `release:
published`): events made with `GITHUB_TOKEN` start no other workflows. So:

| Setup | What happens |
|---|---|
| `draft: true` (the default) | A person publishes the draft, which starts them. Works with or without `RELEASE_TOKEN`. |
| `draft: false` with `RELEASE_TOKEN` | The release is created with that token, so publishing it starts them. |
| `draft: false` without `RELEASE_TOKEN` | Nothing starts them; the run's summary warns. Call them from the caller instead, after the release job (below), or run them by hand. |

Chaining from the caller needs no token:

```yaml
  homebrew:
    needs: release
    if: needs.release.outputs.published == 'true' && needs.release.outputs.draft != 'true'
    uses: {{SHIP_REPO}}/.github/workflows/publish-homebrew.yml@{{SHIP_SHA}} # {{SHIP_VERSION}}
    permissions: { contents: read, id-token: write }
    secrets:
      TAP_TOKEN: ${{ secrets.TAP_TOKEN }}
    with:
      tag: ${{ needs.release.outputs.tag }}
      # tap, kind, name, template, checksums as in section 4
```

A tag pushed with `RELEASE_TOKEN` does start workflows on `push: tags`; a caller that also
releases on pushed tags would then release a second time, so keep the caller on
`workflow_dispatch` alone when it passes `RELEASE_TOKEN`.

### The caller

```yaml
name: Release
on:
  workflow_dispatch:
    inputs:
      bump:
        description: Version bump
        type: choice
        options: [patch, minor, major, none]
        default: patch
      version:
        description: Exact version, such as 1.0.0 (overrides bump)
        type: string
        default: ""
      dry-run:
        description: Dry run (build and package, release nothing)
        type: boolean
        default: true
permissions:
  contents: read
concurrency:
  group: release
  cancel-in-progress: false
jobs:
  release:
    uses: {{SHIP_REPO}}/.github/workflows/release.yml@{{SHIP_SHA}} # {{SHIP_VERSION}}
    permissions:
      contents: write
      id-token: write
      attestations: write
    # Only the secrets release.yml declares, and only those the project uses.
    secrets:
      RELEASE_TOKEN: ${{ secrets.RELEASE_TOKEN }}
      MACOS_CERTIFICATE_P12: ${{ secrets.MACOS_CERTIFICATE_P12 }}
      # … the rest of the signing secrets below
    with:
      app-name: App
      bump: ${{ inputs.bump }}
      version: ${{ inputs.version }}
      dry-run: ${{ inputs.dry-run }}
      version-files: |
        package.json
      build-matrix: |
        [ ... one entry per platform, below ... ]
      expected-files: |
        ...
```

### Inputs

| Input | Default | Meaning |
|---|---|---|
| `app-name` | required | Display name, for the release title and the tag's message |
| `version-files` | `""` | Files holding the version (above); empty uses the newest tag |
| `bump` | `none` | `patch`, `minor`, `major`, or `none` |
| `version` | `""` | Exact version; overrides `bump` |
| `replace` | `false` | Re-release an already-tagged version (below) |
| `tag-prefix` | `v` | Tag = prefix + version |
| `dry-run` | `false` | Build and package; push, attest, and release nothing |
| `release-branches` | `""` | Shell patterns of other branches a release may run on, such as `release/*` |
| `commit-message` | `Release {version}` | The release commit's message (`{app}`, `{version}`) |
| `build-matrix` | `""` | JSON list of build jobs (below); empty when the caller builds |
| `output-dir` | `dist/release` | Where each build's release files are collected |
| `artifact-prefix` | `packages-` | Prefix of build artifacts the release collects |
| `extra-files` | `""` | Repository files attached as they are, such as install scripts |
| `expected-files` | `""` | Names or shell patterns, `{version}` replaced; empty skips the check. Leave out `SHA256SUMS`: it's written after the check |
| `strict-files` | `true` | Fail on unexpected files |
| `macos-sign` | `true` | Import identities on macOS jobs with `app` or `macos-signing` when secrets exist |
| `macos-notarize` | `true` | Notarize when the App Store Connect secrets exist |
| `macos-require` | `""` | For real releases, fail unless these exist: `application`, `installer`, `notarization` |
| `attest` | `true` | Build provenance for every file; ship's workflow signs it, so checking it takes `--signer-repo` (see verification.md) |
| `draft` | `true` | Create the release as a draft |
| `release-title` | `{app} {version}` | Title template |
| `notes-file` | `""` | Release notes file; empty generates notes |
| `ship-repository`, `ship-ref` | `""` | Where ship's actions come from; empty finds it from the OIDC token |

Outputs: `version`, `tag`, `published`, `draft`. Secrets (all optional): `RELEASE_TOKEN`,
`MACOS_CERTIFICATE_P12`, `MACOS_CERTIFICATE_PASSWORD`, `MACOS_INSTALLER_CERTIFICATE_P12`,
`APPLE_TEAM_ID`, `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID`,
`APP_STORE_CONNECT_KEY_P8`, `WINDOWS_SIGNING_SECRETS`; see [signing.md](signing.md).

### `build-matrix` entries

One build job per entry. Lists may be JSON arrays or strings separated by spaces, commas,
or newlines. File paths are relative to the repository root. Output names take
`{version}`, and the placeholders listed per field.

| Field | Meaning |
|---|---|
| `name` | **Required.** Artifact suffix and `SHIP_PLATFORM`, such as `macos-universal` |
| `runner` | **Required.** `ubuntu-22.04`, `ubuntu-22.04-arm`, `windows-latest`, `windows-11-arm`, `macos-15`, … |
| `build` | **Required.** The project's build command: compiles the program (and may leave release files in `SHIP_OUTPUT_DIR` itself) |
| `shell` | `bash` (default) or `pwsh`, for `setup` and `build` |
| `timeout` | Minutes; default 60 |
| `env` | Variables for every later step, `${NAME}` expanded (below) |
| `summary` | A Markdown line for the run's summary |
| `setup` | Escape hatch: a command before `build`, for a tool no field covers |
| `arch` | Windows: `x64`, `arm64`, or `x86` for `msi` and `nsis`; default the runner's |

**Tools** (also the inputs of the `setup-tools` action): `rust` (`stable`, `1.86`, `true`,
or `file` for `rust-toolchain.toml`; implied by the next three), `rust-targets`,
`rust-components`, `cargo-tools` (`name@version`, prebuilt where possible, else `cargo
install --locked`), `rust-cache` (`false` to skip), `rust-cache-key`, `rust-cache-workspaces`
(`path -> target`), `rust-cache-directories`, `rust-cache-save`; `node` (implied by `pnpm`),
`pnpm` (a version, or `true` for `packageManager`), `node-dir`, `node-install`; `python`,
`pip-packages`; `dotnet`, `wix`, `wix-extensions`, `nsis-version`; `apt-packages`,
`brew-packages`, `choco-packages`; `cache-paths` and `cache-key-files`. The packaging fields
install their own tools (dmgbuild, WiX, NSIS, nfpm) when they're missing.

**macOS**

| Field | Meaning |
|---|---|
| `app` | The `.app` the build made. ship signs it inside out (hardened runtime; a secure timestamp with a Developer ID identity, ad hoc without one), notarizes and staples it when the API key is set, and packages it |
| `entitlements`, `nested-entitlements` | Entitlements files for the app and for nested apps and executables |
| `architectures` | Architectures every Mach-O file must hold, such as `["arm64", "x86_64"]` for a universal app |
| `macos-signing` | `true` to import the identities on a job without `app` (for a build command that signs itself); `false` to skip them |
| `dmg` | A disk image (fields below), signed with the application identity and notarized |
| `pkg` | An installer package (fields below), signed with the installer identity and notarized |
| `notarize` | More files to notarize and staple after packaging |

`dmg` fields (the `package-dmg` action's inputs): `output` (`{app}`, `{version}`, `{arch}`
= `universal`, `arm64`, or `x86_64`; default `{app}-{version}-macos-{arch}.dmg`),
`volume-name`, `background`, `icon` (the volume's), `window-size` (content size, such as
`640x360`; the title bar is added), `icon-size` (128), `text-size` (13), `app-position` and
`applications-position` (`X,Y` or `[X, Y]`), `hide-extension`, `format` (UDZO),
`filesystem` (HFS+); or `settings`, the project's own dmgbuild settings file, with `defines`
(object) passed to it.

`pkg` fields (the `package-pkg` action's inputs): `identifier` (**required**; the receipt's
name), `output` (as for `dmg`), `install-location` (`/Applications`); the project's own
`distribution` (Distribution.xml with `@PACKAGE_ID@`, `@VERSION@`,
`@MINIMUM_SYSTEM_VERSION@`, `@HOST_ARCHITECTURES@`, `@COMPONENT@`, `@TITLE@`,
`@INSTALL_LOCATION@` filled), `component-plist`, `scripts` (preinstall and postinstall),
and `resources`; or, without `distribution`, one made from `title`, `min-os` (default the
app's `LSMinimumSystemVersion`), `host-architectures` (default the app's), `background`,
`background-dark`, `welcome`, `license`, `conclusion`: no choices, root volume only. Without
`component-plist` the app is installed not relocatable and not version-checked
(`relocatable: true` to change the first).

**Windows** (unsigned unless `windows-sign` is set)

| Field | Meaning |
|---|---|
| `msi` | `source` (**required**, the project's `.wxs`), `output` (`{name}` = the source's base name, `{version}`, `{arch}`), `extensions` (such as `WixToolset.UI.wixext`, at WiX's version unless `name/version`), `defines` (object), `wix` (version to install, `5.0.2`). ship defines `Version` (numbers only) and `Arch` |
| `nsis` | `script` (**required**, the project's `.nsi`, whose `OutFile` is `"${OUTFILE}"`), `output` (default `{name}-{version}-windows-{arch}-setup.exe`), `defines` (object). ship defines `VERSION`, `VERSION_NUMBERS` (numbers only, for `VIProductVersion`), `ARCH`, and `OUTFILE` |
| `windows-sign` | The signing hook: `command` (PowerShell that signs `$env:SHIP_SIGN_FILE`), `files` (programs to sign before packaging, such as `["target/release/*.exe"]`), `secrets` (names the `WINDOWS_SIGNING_SECRETS` secret must hold; each of its `NAME=value` lines becomes an environment variable of the command). The MSI and setup program are signed after they're built |

In `defines`, `${NAME}` expands environment variables (`${GITHUB_WORKSPACE}` for absolute
paths), and `powershell-encoded:<file>` becomes that script as PowerShell's
`-EncodedCommand` takes it, for custom actions that run a script.

**Linux and archives**

| Field | Meaning |
|---|---|
| `linux` | `config` (**required**, the project's [nfpm](https://nfpm.goreleaser.com) config, where `${VERSION}`, `${ARCH}` (amd64, arm64), and `${MACHINE}` (x86_64, aarch64) are set), `formats` (`deb rpm tar.gz`), `deb-name` (`{name}_{version}_{debarch}.deb`), `rpm-name` (`{name}-{version}-1.{rpmarch}.rpm`), `tarball-name` (`{name}-{version}-linux-{machine}.tar.gz`; its stem is the top folder); names may also use `{pkgversion}`, a pre-release's version as the packages hold it (`1.2.0~rc.1`), `env` (object, more variables for the config). The tarball holds the .deb's files |
| `archive` | `output` (ending in `.tar.gz` or `.zip`; `{version}`, `{platform}`), `files` (list; `path=>name` renames; the program, `README.md`, `LICENSE`, and [`THIRD-PARTY-NOTICES.md`](repo-files.md#third-party-notices)), `top-folder` (`true`) |

### Environment for build commands

| Variable | Value |
|---|---|
| `SHIP_VERSION`, `SHIP_TAG` | The version being released and its tag |
| `SHIP_PLATFORM` | The entry's `name` |
| `SHIP_OUTPUT_DIR` | `output-dir`, already created |
| `SHIP_DRY_RUN` | `true` or `false` |
| `SHIP_KEYCHAIN`, `SHIP_SIGN_IDENTITY`, `SHIP_INSTALLER_IDENTITY`, `SHIP_TEAM_ID` | On macOS signing jobs, for a build that signs itself; empty when not available |
| `SHIP_NOTARY_KEY_PATH`, `SHIP_NOTARY_KEY_ID`, `SHIP_NOTARY_ISSUER_ID` | The App Store Connect key, when notarization is available |

`env` gives a build command the names it already uses: `${NAME}` in a value is replaced
with that variable; `SHIP_NOTARY_KEY_P8` (the key in base64) is available there only. It's
set before the tools are installed, and again once the signing identities are imported
(just before `build`, after every tool and `setup`), so values that refer to signing
variables are filled for the build.

### Second mode: the project builds, ship releases

Only when a build needs something the matrix can't express, such as a third-party action of
its own: keep a build workflow in the project that runs ship's `version` action (or takes
the version from it), uploads artifacts named `<artifact-prefix><anything>`, and call
`release.yml` with an empty `build-matrix` in a job that `needs` the builds. The packaging
actions work the same in the project's own jobs:

```yaml
- uses: {{SHIP_REPO}}/actions/macos-sign@{{SHIP_SHA}} # {{SHIP_VERSION}}
  with: { app: dist/App.app, identity: "${{ steps.signing.outputs.sign-identity }}" }
- uses: {{SHIP_REPO}}/actions/package-dmg@{{SHIP_SHA}} # {{SHIP_VERSION}}
  with: { app: dist/App.app, version: "${{ needs.version.outputs.version }}" }
```

### Composite actions

| Action | Does |
|---|---|
| `actions/version` | Next version from bump or exact version, checks, writes the version files; outputs `version`, `tag`, `previous`, `prerelease`, `mode`, `sha`, `patch` |
| `actions/setup-tools` | The matrix's tool fields as inputs |
| `actions/set-env` | Sets variables from a JSON object, expanding `${NAME}` |
| `actions/macos-signing`, `macos-signing-cleanup` | Imports Developer ID identities and the API key into a temporary keychain, and removes them |
| `actions/macos-sign` | Signs an app inside out; checks architectures; outputs `arch`, `signing` |
| `actions/notarize` | Notarizes, staples, and assesses .app, .dmg, .pkg, and .zip files |
| `actions/package-dmg`, `package-pkg` | The disk image and installer package |
| `actions/package-msi`, `package-nsis`, `sign-windows` | The MSI, the setup program, and the signing hook |
| `actions/package-linux` | .deb, .rpm, and .tar.gz from an nfpm config |
| `actions/package-archive` | A .tar.gz or .zip of a tool's files |
| `actions/checksums`, `check-files`, `render-template` | `SHA256SUMS`, the expected-files check, template filling |
| `actions/push-commit` | Commits what's staged and pushes it, rebasing and retrying when another push got there first |

## 4. Publishing to Homebrew

Caller (`.github/workflows/publish-homebrew.yml`), run when a release is published:

```yaml
on:
  release:
    types: [published]
  workflow_dispatch:
    inputs:
      tag: { description: Release tag, required: true, type: string }
      dry_run: { description: Render and check only, type: boolean, default: true }
jobs:
  homebrew:
    uses: {{SHIP_REPO}}/.github/workflows/publish-homebrew.yml@{{SHIP_SHA}} # {{SHIP_VERSION}}
    permissions: { contents: read, id-token: write }
    secrets:
      TAP_TOKEN: ${{ secrets.TAP_TOKEN }}
    with:
      tag: ${{ github.event.release.tag_name || inputs.tag }}
      dry-run: ${{ github.event_name == 'workflow_dispatch' && inputs.dry_run }}
      tap: owner/homebrew-tap
      kind: cask
      name: app
      template: packaging/homebrew/app.rb.template
      checksums: |
        SHA256_DMG=App-{version}-macos-universal.dmg
```

Inputs: `tag`, `tap`, `kind` (`cask`|`formula`), `name`, `template`, `checksums`,
`values`, `tag-prefix`, `dry-run`, `audit` (default `true`; findings are warnings), `help`
(a sentence added to the missing-token and missing-release messages), `ship-repository`,
`ship-ref`. Secret: `TAP_TOKEN`. Output: `published`.

It refuses drafts, skips pre-releases, renders the template from the tagged commit with the
release's `SHA256SUMS`, runs `brew style` and `brew audit --online`, and pushes
`Casks/<name>.rb` or `Formula/<name>.rb` to the tap; when another project pushed to the tap
at the same moment, it rebases onto that push and retries. Without `TAP_TOKEN`, or as a dry run, it
renders and checks only.

Templates: `$SHIP_ROOT/templates/homebrew/cask.rb.template` and `formula.rb.template`.
Their `homepage` is `{{HOMEPAGE}}`: the download page when one is planned, even before
it's live, else the repository. The workflow renders the template from the tagged commit,
so a change made after tagging shows up from the next release; to fix the published cask
now, edit it in the tap.

**A command-line tool's formula**:

- **macOS only** unless the owner wants Linux too: drop the template's `on_linux` block,
  and Linux users get the install script.
- **`desc` is at most 80 characters**, or `brew audit` fails it; plan the one-line summary
  with that limit.
- **No setup in the formula.** Homebrew can't run a per-user setup
  ([install-uninstall.md](install-uninstall.md#setup-as-part-of-installing)), so a tool that
  needs one gets a plain formula with one caveat:

  ```ruby
  def caveats
    "Finish setting up with: <tool> install"
  end
  ```

**The tap**: a public repository `owner/homebrew-tap` with at least one commit. Users run
`brew install --cask owner/tap/app`. **The token**: a fine-grained token limited to the tap,
Contents: read and write; the user sets it with `gh secret set TAP_TOKEN` at the prompt. One token
serves every project that publishes to the tap; if the user keeps it in a password manager, set it from
there (see `signing.md`, "Where the secrets come from").

## 5. Pages

See [site.md](site.md). The caller grants `contents: read`, `pages: write`, `id-token: write`
and calls `{{SHIP_REPO}}/.github/workflows/pages.yml@{{SHIP_SHA}}` with `path` (default `site`) and
optional `build-command`.

## Pinning ship, and passing secrets

Fill `{{SHIP_REPO}}`, `{{SHIP_SHA}}`, and `{{SHIP_VERSION}}` in every caller:

- `{{SHIP_REPO}}` is where the user's ship comes from: the `origin` of the checkout the
  skill runs from (`git -C "$SHIP_ROOT" remote get-url origin`), the canonical
  `farhadzaidi/ship`, or a fork the user names. Ask when it isn't clear.
- `{{SHIP_SHA}}` is a **full commit SHA**, never a moving tag such as `@v1`, so a moved tag
  can't change what runs with the project's secrets. Take the newest release tag unless
  the user picks another, and resolve it to its commit:

  ```sh
  tag="$(git ls-remote --tags --refs "https://github.com/$SHIP_REPO.git" 'v*.*.*' |
    sed 's|.*refs/tags/||' | sort -V | tail -n 1)"
  gh api "repos/$SHIP_REPO/commits/$tag" --jq .sha
  ```
- `{{SHIP_VERSION}}` is that tag, kept as a comment after the SHA (`@<sha> # v1.0.0`), for
  people and for update tools such as Dependabot and Renovate, which update both together.

Pass only the secrets each reusable workflow declares, by name, never `secrets: inherit`
(which hands every repository secret to the called workflow):

| Workflow | Secrets it declares |
|---|---|
| `release.yml` | `RELEASE_TOKEN`, `MACOS_CERTIFICATE_P12`, `MACOS_CERTIFICATE_PASSWORD`, `MACOS_INSTALLER_CERTIFICATE_P12`, `APPLE_TEAM_ID`, `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_KEY_P8`, `WINDOWS_SIGNING_SECRETS` |
| `publish-homebrew.yml` | `TAP_TOKEN` |
| `pages.yml` | none |

ship's workflows check out its actions from the same commit, found from the job's OIDC
token, which is why callers grant `id-token: write`; `ship-repository` and `ship-ref`
override it (a workflow run for a pull request from a fork gets no OIDC token, so it must
set both).

## Releasing

The agent runs these steps with `gh`, or the user runs them from the Actions tab (Release →
Run workflow).

1. Run the release with **dry run** ticked, picking the bump or typing a version
   (`gh workflow run release.yml -f version=X.Y.Z -f dry-run=true`), and check the artifacts.
2. Run it again with dry run unticked. It commits "Release X.Y.Z", tags it, and drafts the
   release.
3. The agent writes the release notes and sets them on the draft (below), then publishes.
   Publishing triggers Homebrew.

Two steps wait for the user: the real run (step 2) and publishing (step 3). At each, stop and
ask; for publishing, give the draft's link so they can read the notes there. When the user
says go, do the step yourself (`gh release edit vX.Y.Z --draft=false --latest` to publish)
rather than telling them to; they can still publish from the draft's page if they'd rather.
If the user said up front to release without a review, publish once the notes are on.

A macOS job that GitHub cancels while it waits for a runner (after about 15 minutes in the
queue, with no steps run) is a shortage of runners, not a failure of the build: run
`gh run rerun <run> --failed`, which keeps the builds that passed.

**Re-releasing a version** (`replace`), only while nobody uses it yet, such as fixing
metadata just after a first release: run the release with the same version and `replace`
ticked. Once every build passes, the tag moves to the run's commit, the published release
gives way to a new draft carrying its notes, and publishing that draft runs Homebrew again.
Nothing downloadable keeps the earlier build, but machines that installed it don't see the
new one as an update (same version), so reinstall there; a Mac with Homebrew's cached
download may need `brew cleanup` once. Once people use a version, release a new one
instead.

### Release notes

GitHub's generated notes list merged pull requests, which says little to people who use the
app, and nothing when work goes straight to the default branch. Write them instead, short
and for users:

- **First release**: a line or two on what the app is, then how to install it on each
  platform (the same commands and requirements as the README), the SmartScreen step if
  Windows builds are unsigned, and links to the README and to bug reports.
- **Later releases**: from the commits since the last tag, grouped as **New**, **Fixed**,
  and **Changed**, a line each, in the user's words, not the commits'. Add anything people
  must do after upgrading (such as granting a permission again). Leave out refactors,
  tests, and CI.

Show the notes in the conversation, then put them on the draft:

```sh
gh release edit vX.Y.Z --notes-file notes.md
```

Write `notes.md` somewhere ignored, such as the build folder. A project that keeps a
changelog can pass the release workflow's `notes-file` input instead.
