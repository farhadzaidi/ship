# Phase 10: Verification (optional)

Ask first: does the user want the release check on test machines, and which machines do they
have? Everyday changes need none; the developer's own use and CI cover them.

## Release check: the dry run on a test machine

Every release, after CI is green: run a signed dry run that builds every OS, then on each OS
install its files through **every install method the project ships**, on a test machine (a
throwaway VM or a spare computer, never the user's own machine or accounts):

- each installer and package (.dmg, .pkg, MSI, setup program, .deb, .rpm), each archive, each
  install script pointed at a local copy of the dry run's files through the script's
  releases-URL variable, and each package manager through a local tap holding them;
- for each: install, first run (permission prompts, first-run setup), upgrade from the
  previous release with the program running, and uninstall through each path (the program's
  own command, the uninstall script, the OS's uninstaller) with nothing left behind and
  settings kept or deleted as promised.

It's a smoke test, one pass per method, not feature testing. Get the files with
`gh run download <run-id> --repo owner/app --dir <scratch>` and check them against
`SHA256SUMS`.

Which host tests what: each host tests its own architecture. A Mac with Apple silicon covers
macOS, Windows on Arm64, and Linux on Arm64; an x86-64 Linux PC covers Windows and Linux on x64.
macOS needs a Mac, as signing and notarization do; those happen in the dry run, on GitHub's
macOS runners. Say in the report which OS and architecture pairs weren't tried.

Dry-run macOS files from a run without signing secrets are unsigned; Gatekeeper behavior is
tested in the hand-off.

## Hand-off: the user tests the real downloads

After the draft release exists (signed and notarized), the user tests what users will get.
Files must be marked as downloaded so the OS treats them as users' downloads would:

- Download through a browser (sets quarantine on macOS and Mark-of-the-Web on Windows), or
- macOS: `xattr -w com.apple.quarantine "0081;$(printf %x $(date +%s));Safari;" <file>` on
  a file fetched another way.

Checklist (adapt to the chosen channels):

- [ ] macOS .dmg: opens without a Gatekeeper warning; drag to Applications; app launches;
      `spctl -a -vv /Applications/App.app` says "Notarized Developer ID".
- [ ] macOS .pkg: installs to /Applications with no location choice; branding looks right.
- [ ] Windows setup.exe and .msi: SmartScreen behavior as expected (warning if unsigned);
      Start menu entry; Settings → Apps entry with icon; uninstall from there.
- [ ] Linux .deb / .rpm / .tar.gz: install, desktop entry and icon, uninstall.
- [ ] Install scripts: fresh install, run again (up to date), upgrade path.
- [ ] Windows CLI: test as a standard user whose profile path has a space (the SSH
      session's `%TEMP%` is then an 8.3 short path), and run the program from cmd.exe by
      its bare name too: cmd.exe starts it by PATHEXT's spelling, `app.EXE`, so a check of
      its own file name must ignore case.
- [ ] Windows .zip, unsigned: extracted by Explorer from a browser download, the .exe
      carries the Mark of the Web, and a double-click shows "Windows protected your PC"
      (More info → Unknown publisher, Run anyway). Run from a terminal it doesn't ask, and
      `irm … | iex` adds no Mark of the Web, so the install script never triggers it.
- [ ] Uninstall script and in-app uninstall: settings kept; `--delete-settings` deletes them.
- [ ] Homebrew (after publishing): `brew install --cask owner/tap/app`, `brew upgrade`,
      `brew uninstall`, `brew uninstall --zap`.
- [ ] The checksums match, in the folder holding the downloads:
      `sha256sum --check --ignore-missing SHA256SUMS` on Linux,
      `shasum -a 256 --check --ignore-missing SHA256SUMS` on macOS, and on Windows
      `(Get-FileHash <file> -Algorithm SHA256).Hash` against the file's line; and
      `gh attestation verify <file> --repo owner/app --signer-repo farhadzaidi/ship` passes
      (ship's workflow signs the files, so without `--signer-repo` it fails; a fork of ship
      names itself there).
- [ ] Download page links point at the new files.

## Release-day checklist

- [ ] Default branch green in CI; README and docs match the release.
- [ ] The version files agree (the release workflow checks, and bumps them itself).
- [ ] Dry run on the release commit succeeded; artifacts tested.
- [ ] Signing secrets present (`gh secret list`); certificates and `TAP_TOKEN` not expired.
- [ ] The release workflow runs with dry run unticked once the user says go
      ([pipeline.md](pipeline.md#releasing)); it commits "Release X.Y.Z", tags `vX.Y.Z`, and drafts the release only if every build passes.
- [ ] Release workflow green; the draft holds every expected file plus `SHA256SUMS`;
      macOS summary says signed and notarized.
- [ ] Hand-off checklist done on the draft's files.
- [ ] Release notes written for users and set on the draft ([pipeline.md](pipeline.md#release-notes)):
      what changed, upgrade notes such as re-granting permissions, SmartScreen note if
      unsigned.
- [ ] The repository's About box has its description, website, and topics.
- [ ] Every package carries `THIRD-PARTY-NOTICES.md`, and CI fails when it's out of date.
- [ ] Every channel names the same developer and homepage ([installers.md](installers.md#who-makes-it-and-where-it-lives-the-same-on-every-channel)), the download page when one is planned, not the repository; the AppStream file validates.
- [ ] The release is published once the user says go: by the agent, unless the user publishes
      it themselves ([pipeline.md](pipeline.md#releasing)).
- [ ] Homebrew workflow green; tap updated (stable versions only).
- [ ] Download page serves the new files.
- [ ] Announce, if the user wants.
