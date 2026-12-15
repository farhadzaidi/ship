---
name: ship
description: >-
  Release a downloadable program (a command-line tool or a desktop app) on macOS, Windows,
  and Linux: decide where to ship it (GitHub Releases, Homebrew, install scripts, Linux
  packages, installers, a download site), audit the repository, set up ship's reusable
  GitHub Actions release pipeline (version bump, build, package as dmg, pkg, MSI, NSIS, deb,
  rpm, and archives, sign and notarize, release), install and uninstall scripts, a Homebrew
  tap, a download page, and pre-release testing. Use when someone wants to release,
  package, distribute, sign, notarize, or publish a CLI or GUI app, or to get its
  repository ready for a public release (license, CLA, privacy policy, code review, docs).
  Not for websites or hosted services.
---

# ship

This skill takes a program that works to one people can download and install, and keeps
releasing it the same way. It covers the decisions (platforms, channels, signing), the
repository's readiness, and the release pipeline, which is ship's reusable GitHub Actions
workflow: the project keeps only its build command, its own config files and images, its
install and uninstall scripts, and its tests.

## How to work

- **Run the linked skill.** Before starting, install it by linking ship's `skill/ship`
  folder into the agent's skills folder (ship's README), so every session and agent loads
  the current version rather than a copy.
- **Agents read the skill itself.** A brief for another agent points at this file and the
  phase's reference and adds only the project's facts; a summary drops details and goes
  stale when the skill changes.
- **Don't model a project on another one ship released.** Start from this skill, the
  templates, and the user's answers; one project's choices (a GUI's README or site) don't
  fit the next.
- **Settle the plan with the user.** Each phase has decisions that are the user's (channels,
  names, signing). Offer the options with their trade-offs and a recommended default.
- **Skip what doesn't apply.** A CLI may need no installer or download page. Say what you're
  skipping and why, in one line.
- **Keep a running list of decisions** (platforms, channels, signing, release file names) in
  the conversation; write it into the project's release docs if the user wants.
- **One phase at a time.** Summarize each before moving on.
- **Report before changing.** Audits report findings; changes follow the user's OK.

## Finding ship's files

Templates live in ship's repository, two folders up from this file (`skill/ship/SKILL.md`).
The skill is usually a link to that folder, so resolve the link of the folder holding this
file, for example:

```sh
SHIP_ROOT="$(cd "$(dirname "$(readlink -f <path to this SKILL.md>)")/../.." && pwd)"
ls "$SHIP_ROOT/templates"
```

If that doesn't resolve (the skill was copied, not linked), ask where ship is checked out,
or clone it into a scratch folder from the repository the user names (by default the
canonical `https://github.com/farhadzaidi/ship`, or their fork).

Projects never copy ship's workflows or actions; they call them, pinned to a full commit
SHA with the release tag as a comment, and pass only the secrets each workflow declares
(never `secrets: inherit`):

```yaml
uses: {{SHIP_REPO}}/.github/workflows/release.yml@{{SHIP_SHA}} # {{SHIP_VERSION}}
```

The templates hold those three placeholders; [pipeline.md](references/pipeline.md#pinning-ship-and-passing-secrets)
says how to fill them. After adopting any template, check nothing is left unfilled:
`grep -rnE '\{\{[A-Z0-9_]+\}\}' .` (it skips GitHub's `${{ … }}` expressions).

## Phases

In order. The optional ones are offered during intake, each with a default for the kind of
project; skip the rest of an optional phase as soon as the user says no.

1. **Intake** ([references/intake.md](references/intake.md)): what kind of program (CLI,
   desktop GUI, both), which platforms and CPU architectures, which channels (GitHub
   Releases by default; install scripts; Homebrew; Scoop; Linux packages; installers;
   language registries; app stores only on request), signing, a GUI's command line, and
   which optional phases to run. Ends with a one-screen plan the user approves.
2. **Readiness audit and repository files** ([references/audit.md](references/audit.md),
   [references/repo-files.md](references/repo-files.md)): personal information and secrets
   in code and history, README accuracy, tests and lint, where the version is written,
   repository hygiene; and the repository files the project wants (license, third-party
   notices, privacy policy, CLA, CONTRIBUTING, AGENTS.md), from ship's templates, and the
   repository's About box.
   Report, then fix what the user accepts.
3. **Code quality, optional** ([references/code-quality.md](references/code-quality.md)): a
   review against the project's own conventions and a default checklist the user adapts;
   findings first, fixes in reviewable rounds.
4. **Release pipeline** ([references/pipeline.md](references/pipeline.md)): the project's
   version files, CI, and a short caller of ship's `release.yml`: the build matrix with each
   platform's build command and packaging fields, the expected files, a dry run, then the
   first release, with release notes written for users on the draft. The real run and
   publishing wait for the user's go, then the agent does them. `publish-homebrew.yml` for
   a tap.
5. **Signing and secrets** ([references/signing.md](references/signing.md)): Developer ID
   certificates and an App Store Connect key for macOS, put into GitHub secrets without
   ever printing them (straight from the user's password manager, if they keep one);
   Windows signing through the `windows-sign` hook, if the user wants it.
6. **Install and uninstall design** ([references/install-uninstall.md](references/install-uninstall.md)):
   a GUI's command line; an `uninstall` command as the single source of truth when the app
   needs one; install scripts that detect the system, verify checksums, upgrade the way the
   program was installed, and put the command on PATH.
7. **Installers** ([references/installers.md](references/installers.md)): the project's
   config for each one (a dmg window, a .pkg that always installs to /Applications, MSI and
   NSIS with light branding, one nfpm config for the Linux packages), packaged by ship, each
   naming the same developer and homepage, with AppStream metadata for Linux.
8. **Download site, optional** ([references/site.md](references/site.md)): GitHub Pages from
   `site/`, started from ship's template; several directions and palettes offered and
   mocked up first, shaped by the kind of app.
9. **Docs, optional** ([references/docs.md](references/docs.md)): a compact README for
   users that points to the download page, shaped by the kind of app (a CLI's links to its
   command reference), CONTRIBUTING for developers, and `docs/` only if the architecture
   needs it; planned and previewed rendered before anything is written.
10. **Verification, optional** ([references/verification.md](references/verification.md)):
    install the dry run's files through every install method on a test machine for each
    OS, a checklist for the user to test the signed downloads, and the release-day list.

## Guardrails

- Never push to the default branch, start a real (not dry-run) release, publish a release,
  or push to a tap without the user's explicit OK.
- Never print, echo, log, or commit a secret. Pipe secrets straight into `gh secret set`, and
  don't read private keys into the conversation. Never ask for or hold a password manager's
  master password or session key; the user unlocks it.
- Keep READMEs accurate and short; change their structure only in the docs phase.
- Respect the machine: check free memory and disk before virtual machines or containers, run
  one heavy job at a time, and run long jobs in the background.
- Only stable versions go to package managers; pre-releases stay on GitHub Releases.
- Pin every reusable workflow and action to a full commit SHA, and pass secrets by name.
- Discuss any new command or flag in the program with the user before adding it.
- Don't change the user's system settings, keychains, or installed apps without asking.
