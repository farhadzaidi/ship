# Templates

Starting points for the files that live in a project. Copy what the project needs, fill the
placeholders, and delete what it doesn't ship.

Two kinds of placeholder:

- `{{NAME}}`: filled once, when adopting the template.
- `@NAME@`: filled on every release by ship (the installer definition's `@VERSION@` and
  friends, Homebrew templates through `render-template`). `{version}` in workflow inputs and
  `${VERSION}` in the nfpm config are the same version.

| Folder | What's there |
|---|---|
| `workflows/` | Callers of ship's workflows: `release-gui.yml`, `release-cli.yml`, `publish-homebrew.yml`, `pages.yml`; a starting `ci.yml`; and `cla.yml`, a CLA bot |
| `repo/` | Repository files: `PRIVACY.md`, `CLA.md`, `CONTRIBUTING.md`, and `AGENTS.md` with a `CLAUDE.md` that points to it. The license is fetched instead (see the skill's repository-files reference) |
| `install/`, `uninstall/` | The one-line install and uninstall scripts, attached to each release. Settings are in a block at the top of each |
| `homebrew/` | A cask (GUI apps) and a formula (command-line tools) |
| `macos/` | The installer's welcome and conclusion pages, and, for what ship's inputs don't cover, a product definition, a component list, and dmgbuild settings of the project's own |
| `windows/` | WiX 5 branding with a minimal dialog set, and NSIS branding and pages, for the project's `.wxs` and `.nsi` |
| `linux/` | `nfpm.yaml`, the one config for the .deb, .rpm, and .tar.gz, a desktop entry, and the AppStream metadata software centers show |
| `notices/` | cargo-about's config and template for a Rust app's `THIRD-PARTY-NOTICES.md` (see the skill's repository-files reference) |
| `site/` | A download page for GitHub Pages; its own top comment lists what to fill |

Common placeholders:

| Placeholder | Example |
|---|---|
| `{{SHIP_REPO}}` | `farhadzaidi/ship`, or a fork: where the callers take ship's workflows from |
| `{{SHIP_SHA}}` | The full 40-character commit of ship to use, never a moving tag: `gh api repos/{{SHIP_REPO}}/commits/v1 --jq .sha` |
| `{{SHIP_VERSION}}` | The release tag that commit is, such as `v1.0.0`, kept as a comment for people and update tools |
| `{{APP_NAME}}` | `My App`, as people see it |
| `{{APP_COMMAND}}` | `my-app`, the command or executable name |
| `{{SHORT_DESCRIPTION}}` | `Arrange windows into zones`, one line, the same in the cask, packages, and the repository's About box |
| `{{HOMEPAGE}}` | The download page, such as `https://owner.github.io/my-app/`, or the repository when there's no site; the same as the About box's website |
| `{{OWNER}}`, `{{REPO}}` | `owner`, `my-app` |
| `{{BUNDLE_ID}}`, `{{APP_ID}}` | `io.github.owner.MyApp` |
| `{{PACKAGE_NAME}}` | `my-app`, the deb and rpm name |
| `{{UI_DIR}}` | `ui`, the folder with the front end's `package.json` |
| `{{CASK}}`, `{{TAP}}` | `my-app`, `owner/tap` |
| `{{PUBLISHER}}` | The name Windows shows as the publisher |
| `{{DEVELOPER_NAME}}`, `{{DEVELOPER_ID}}` | Who makes the app, as every channel names them (the publisher, the .rpm's vendor, the AppStream developer, the macOS copyright), and their reverse-DNS ID, such as `io.github.owner` |
| `{{MAINTAINER_NAME}}`, `{{MAINTAINER_EMAIL}}` | Who to contact about the Linux packages; a GitHub noreply address works |
| `{{MINIMUM_MACOS}}`, `{{MINIMUM_MACOS_NAME}}` | `14.0` and `sonoma`: the app's `LSMinimumSystemVersion`, as a number and as Homebrew names it |
| `{{TARGETS}}` | The Rust targets the app ships for, quoted and comma-separated, such as `"x86_64-unknown-linux-gnu", "aarch64-apple-darwin"` |
| `{{ENV_PREFIX}}` | `MY_APP`, so tests can set `MY_APP_RELEASES_URL` to a local copy of the releases |

To find any left after adopting (GitHub's `${{ … }}` expressions don't match):

```sh
grep -rnE '\{\{[A-Z0-9_]+\}\}' .
```
