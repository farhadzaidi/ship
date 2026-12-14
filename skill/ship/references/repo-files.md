# Repository files (part of Phase 2)

The files around the code that a public release needs: a license, and, as the project
wants them, a privacy policy, a contributor agreement, contributing notes, and notes for
coding agents; plus the repository's [About box](#the-repositorys-about-box). Ask which the
project wants; skip what it already has and only check those for consistency (the audit
does that). Templates are in `$SHIP_ROOT/templates/repo/`.

| File | When | Template |
|---|---|---|
| `LICENSE` | Always, for anything published | Fetched (below) |
| `PRIVACY.md` | The app stores data, asks for permissions, or uses the network; app stores require one | `PRIVACY.md` |
| `CLA.md` + `.github/workflows/cla.yml` | The owner may sell, relicense, or dual-license contributions | `CLA.md`, `$SHIP_ROOT/templates/workflows/cla.yml` |
| `CONTRIBUTING.md` | The project takes contributions | `CONTRIBUTING.md` |
| `AGENTS.md` + `CLAUDE.md` | People (or the owner) work on it with coding agents | `AGENTS.md`, `CLAUDE.md` |

## License: a short decision guide

Ask the user which of these fits; it's their call, and for anything commercial, a lawyer's.

1. **Open source.** Anyone may use, change, and redistribute it.
   - **MIT**: shortest and most permissive; the common default.
   - **Apache-2.0**: permissive, with an explicit patent grant; preferred by companies.
   - **GPL-3.0** (or AGPL-3.0 for software used over a network): changes and derivative
     works must stay open under the same license.
2. **Source-available.** The code is public, but some uses are reserved.
   - **FSL-1.1** (Functional Source License): no competing commercial use for two years,
     after which each version becomes Apache-2.0 or MIT (pick the future license).
   - **PolyForm** licenses (Noncommercial, Small Business, Shield, …): fixed, readable
     terms for common restrictions.
   - These aren't "open source" by the OSI definition; say so in the README, and expect
     some package managers and distributions to decline them.
3. **Proprietary.** All rights reserved; the repository is usually private, and the
   release files go out under the owner's own terms.

Points to raise:

- **A license on already-public history can't be taken back.** Code published under MIT
  stays available under MIT to anyone who got it; a new license applies only from the
  change on. Decide before the repository goes public, if possible.
- **A CLA matters if the owner may ever sell, relicense, or dual-license.** Without one,
  every contributor keeps the copyright in their part under the project's license, and a
  relicense needs each one's consent.
- Third-party assets (fonts, icons, sounds) keep their own licenses; ship them alongside.
- Third-party code needs [notices](#third-party-notices) in every package.
- Name the license the same way everywhere: the file, package manifests, Linux package
  metadata, the Homebrew formula's `license`, and the README.

Fetch canonical text rather than retyping it, then fill the year and holder:

```sh
gh api /licenses/mit --jq .body >LICENSE          # also apache-2.0, gpl-3.0, agpl-3.0, …
curl -fsSL https://raw.githubusercontent.com/getsentry/fsl.software/main/FSL-1.1-ALv2.template.md >LICENSE.md   # or FSL-1.1-MIT.template.md
curl -fsSL https://raw.githubusercontent.com/polyformproject/polyform-licenses/1.0.0/PolyForm-Noncommercial-1.0.0.md >LICENSE.md   # or Shield, Small-Business, …
```

## Third-party notices

An app that bundles dependencies owes their licenses: MIT, BSD, and Apache all require the
license text to travel with the program. Generate `THIRD-PARTY-NOTICES.md` from the
lockfiles, commit it, and put it beside the license in every package.

| Language | Tool |
| --- | --- |
| Rust | `cargo-about`, configured from `$SHIP_ROOT/templates/notices/` |
| JavaScript bundled into the app | `pnpm licenses list --prod --json`, or `npx license-checker --production --json` with npm |
| Go | `go-licenses report` (and `save` for the texts) |
| Python | `pip-licenses --with-license-file --format=markdown` |

- **Rust**: install with `cargo install --locked cargo-about --features cli`; 0.9 builds no
  binary without the feature. Run `cargo fetch`, then `cargo about generate --frozen`, so
  the file depends on `Cargo.lock` alone. `private = { ignore = true }` leaves the project's
  own crates out; list every target the app ships for, so each platform's crates appear.
  Accept licenses one at a time as it names them; MPL-2.0 is fine in a program when the
  notices say where its source is (crates.io).
- **Only what ships**: production dependencies, not build tools, tests, or dev servers. An
  app with a Rust core and a web front end needs both halves in the one file.
- A package with no license file of its own (some npm packages only name theirs) gets its
  license's name, with the text from elsewhere in the file.
- **Where it goes**: Linux `usr/share/licenses/<package>/` (the rpm marks it `type:
  license`), and in the tarball's file list; macOS the app's `Contents/Resources`; Windows
  beside the programs, for each installer and any uninstall that removes files by name;
  command-line archives' `files`. The README's License section links it.
- **Kept current**: a script writes it, and CI reruns the script and fails when the file
  changed, so a dependency update can't leave it behind.

## Privacy policy

`PRIVACY.md` states plainly what the app does with data: what it stores and where (on the
device only, or elsewhere), what permissions it asks for and why, and what it sends over
the network (update checks, crash reports, telemetry) or that it sends nothing. App stores
and some package catalogues require a link to one. It must match the code: read the code
for network calls, storage, and permission requests before filling it, and recheck it
whenever those change.

## Contributor License Agreement

`CLA.md` is a short individual agreement (a copyright and patent license to the
maintainer, the contributor keeping their copyright). It isn't legal advice: the user
fills the maintainer's legal name and should have it reviewed if the stakes are high.

`templates/workflows/cla.yml` runs the CLA Assistant Lite action, pinned to a commit:
contributors sign by commenting on their first pull request, and signatures are kept in a
file on a separate branch. It runs on `pull_request_target`, so it may comment on pull
requests from forks, and it never checks out or runs their code; keep it that way. The
audit's CLA check covers the Actions policy a public repository needs for that trigger,
and the action's failing first run. The hosted CLA Assistant app is an alternative with no
workflow at all.

## Contributing notes and agent notes

- `CONTRIBUTING.md` (see [docs.md](docs.md)): setup, build, test, and release steps, each
  command in a code block.
- `AGENTS.md` holds the project's conventions for anyone working on it with a coding agent
  (and doubles as a style guide for people): how to build and test, the rules the code
  follows, what not to do, and a pointer to `CONTRIBUTING.md` for the steps.
- `CLAUDE.md` only points to `AGENTS.md`, so there's one source. Other agents read
  `AGENTS.md` directly.

## The repository's About box

What people see beside the code on GitHub, and what search finds. Propose all three, then set
them with the user's OK:

```sh
gh repo edit owner/app \
  --description "One line on what the app does" \
  --homepage "https://owner.github.io/app/" \
  --add-topic macos --add-topic windows --add-topic linux
```

- **Description**: the `{{SHORT_DESCRIPTION}}` line, or a slightly longer version of it.
- **Website**: the download page as soon as one is planned (phase 8), otherwise leave it
  empty. Use the same address as `{{HOMEPAGE}}`, so the About box, Homebrew, and the
  packages agree.
- **Topics**: the platforms, the kind of app, and the language or framework, up to about ten.
