# Phase 5: Signing and secrets

Rules throughout:
- **Never print a secret.** No `cat`, `echo`, or `base64` to the terminal. Pipe straight
  into `gh secret set`, which reads stdin.
- Don't read private keys or passwords into the conversation. The user types passwords
  into prompts themselves.
- Exporting a private key from the keychain is the user's action (Keychain Access, or
  `security export` run with their consent). Explain, then let them do it.
- Delete temporary `.p12`/`.p8` copies after setting secrets; keep the originals in a
  password manager.

## Where the secrets come from

Ask once, before any secret is set: does the user keep release secrets in a password
manager or keychain (Bitwarden, 1Password, macOS Keychain, `pass`, KeePassXC, another), or
nowhere yet?

- **A password manager**: set each GitHub secret by piping straight from its command-line
  tool into `gh secret set`, so the value never appears on screen, in a file, or in the
  conversation. The user unlocks the vault in their own terminal; the agent never asks for
  or holds a master password, session key, or unlock token. Where the tool unlocks through
  its own prompt (a desktop app's approval, a system dialog, gpg-agent), the agent may run
  the pipe and the user approves; otherwise the agent writes out the commands and the user
  runs them in their terminal.
- **Nowhere yet**: the user pastes each value into GitHub's UI (Settings → Secrets and
  variables → Actions) or into `gh secret set`'s prompt, and stores the originals somewhere
  safe afterwards (a password manager, not a plain file); the certificates and the API key
  can't be downloaded again.

The pattern is the same for every tool: read one value to stdout, pipe it into
`gh secret set NAME --repo OWNER/REPO`. Files (a `.p12`, a `.p8`) go through base64 on the
way: `… | base64 | tr -d '\n' | gh secret set …`. Single-line values drop the trailing
newline with `tr -d '\n'`.

| Tool | A field | A file attachment |
|---|---|---|
| Bitwarden (`bw`, after `bw unlock` in the user's shell) | `bw get password "<item>"` | `bw get attachment "<file>" --itemid "<item id>" --raw` |
| 1Password (`op`) | `op read "op://<vault>/<item>/<field>"` | `op document get "<document>"` |
| macOS Keychain (`security`) | `security find-generic-password -s "<service>" -a "<account>" -w` | Export the identity from Keychain Access instead (below) |
| `pass` | `pass show "<path>" \| head -n 1` | Store it base64-encoded; `pass show "<path>"` |
| KeePassXC (`keepassxc-cli`, prompts for the database password) | `keepassxc-cli show -s -a Password "<db.kdbx>" "<entry>"` | `keepassxc-cli attachment-export --stdout "<db.kdbx>" "<entry>" "<file>"` |

For example, with any tool's command in place of `<read>`:

```sh
<read the password> | tr -d '\n' | gh secret set MACOS_CERTIFICATE_PASSWORD --repo OWNER/REPO
<read the .p12 attachment> | base64 | tr -d '\n' | gh secret set MACOS_CERTIFICATE_P12 --repo OWNER/REPO
```

Afterwards, `gh secret list --repo OWNER/REPO` shows the names (never the values). For
another tool, find its "print one field to stdout" command and use the same pattern.

## macOS: Developer ID + notarization

Needed for a disk image or .pkg that opens without Gatekeeper warnings. Requires a paid
Apple Developer Program membership.

### Check what's already there

Assume the Mac's login keychain may already hold the identities and a notarytool profile.
Check before asking for anything:

```sh
security find-identity -v -p codesigning | grep "Developer ID Application"
security find-identity -v -p basic | grep "Developer ID Installer"
xcrun notarytool history --keychain-profile "<profile>"   # ask the user for the profile name
```

- Identities listed with a team ID in parentheses: good. Note the team ID (it's not a
  secret, but don't commit it to a public repository unless the user is fine with that).
- `notarytool history` returns a list (possibly empty): the profile works. An error about
  the profile means it's missing.
- Expired or revoked identities don't show with `-v`.

Report what's present and what's missing. Walk through only the missing parts.

### Create what's missing

**Developer ID Application certificate** (only the team's Account Holder can create one):
1. Keychain Access → Certificate Assistant → Request a Certificate From a Certificate
   Authority. Email and name, "Saved to disk". The private key stays in the login keychain.
2. developer.apple.com/account → Certificates, IDs & Profiles → Certificates → +.
3. Developer ID Application → G2 Sub-CA. Upload the request, download the `.cer`.
4. Double-click the `.cer`; it pairs with the private key in the login keychain.

**Developer ID Installer certificate** (for .pkg): same steps, choosing Developer ID
Installer.

**App Store Connect API key** (notarization without an Apple ID password):
1. appstoreconnect.apple.com → Users and Access → Integrations → App Store Connect API.
   First time: the Account Holder requests access.
2. Team Keys → +. Name it, access "Developer". Download `AuthKey_<KEYID>.p8` (offered only
   once). Note the Key ID and the Issuer ID.
3. Store a local notarytool profile so local builds can notarize:
   `xcrun notarytool store-credentials "<profile>" --key AuthKey_<KEYID>.p8 --key-id <KEYID> --issuer <ISSUER>`.

### Put them into GitHub

The user exports each identity from Keychain Access (login → My Certificates → right-click
→ Export → .p12, with a strong password; use the same password for both). Then:

```sh
base64 <DeveloperIDApplication.p12 | tr -d '\n' | gh secret set MACOS_CERTIFICATE_P12 --repo owner/app
base64 <DeveloperIDInstaller.p12   | tr -d '\n' | gh secret set MACOS_INSTALLER_CERTIFICATE_P12 --repo owner/app
gh secret set MACOS_CERTIFICATE_PASSWORD --repo owner/app     # prompts; the user types it
gh secret set APPLE_TEAM_ID --repo owner/app                  # prompts
gh secret set APP_STORE_CONNECT_KEY_ID --repo owner/app       # prompts
gh secret set APP_STORE_CONNECT_ISSUER_ID --repo owner/app    # prompts
base64 <AuthKey_<KEYID>.p8 | tr -d '\n' | gh secret set APP_STORE_CONNECT_KEY_P8 --repo owner/app
```

With a password manager, each line reads from it instead, as in "Where the secrets come
from" above; store the exported `.p12` files and the `.p8` there too, then delete the
copies on disk. Confirm with `gh secret list --repo owner/app` (names only). For several
apps in one organization, organization secrets (`gh secret set NAME --org ORG --repos a,b`)
set each value once.

Then a dry run: the macOS job summary says whether it signed and notarized.

### Reusable across apps vs per app

| Item | Scope |
|---|---|
| Developer ID Application / Installer certificates | The whole team; reuse for every app. Valid 5 years. |
| App Store Connect API key | The whole team; reuse, or one per app to limit blast radius. Revoke if leaked. |
| notarytool keychain profile | Per machine; reuse for every app. |
| App IDs, provisioning profiles | Per app; only for Mac App Store, iOS, or entitlements that need them. Not needed for Developer ID distribution of most apps. |
| Windows code signing certificate or signing service account | The publisher; reuse for every app. |
| `TAP_TOKEN` | One tap; every app that publishes to that tap shares one token. Keep it in the password manager: GitHub never shows a secret again, so that copy is what each new repository's secret is set from. Note its expiry date with it; when it expires, make a new one and set it in every repository that publishes. |
| `RELEASE_TOKEN` | Per repository: scope a fine-grained token to that repository only. |

The account-wide ones are kept once (in the password manager) and set into each app's
repository from there; only the per-app and per-repository ones are created again.

### Notes

- ship does the macOS signing once the matrix entry names the `app`: it signs nested code
  and then the app with the hardened runtime and a secure timestamp (ad hoc when no
  certificate is set, as in dry runs without secrets), notarizes and staples the app before
  it goes into the disk image and the installer, so it opens offline when copied out, then
  signs, notarizes, and staples the disk image (application identity) and the .pkg
  (installer identity). `entitlements` and `nested-entitlements` take the project's
  entitlements files.
- `macos-require: application,installer,notarization` makes a real release fail rather
  than go out unsigned when a secret is missing or expired.
- Users who ran an ad-hoc-signed build lose privacy grants (Accessibility and others) when
  switching to a signed one; macOS ties grants to the signature. Mention it in release notes.

## Windows code signing (optional)

Costs money (an OV certificate on a hardware token, or a cloud signing service such as
Azure Trusted Signing). Without it, SmartScreen warns on first run: "More info" → "Run
anyway". If the user skips signing, say so in the release notes and on the download page.
If they choose a certificate or a service, ship's `windows-sign` hook runs the signing
command for each program before packaging and for the .msi and setup program after:

```json
"windows-sign": {"command": "signtool sign /fd sha256 /tr http://timestamp.example.com /td sha256 /f cert.pfx /p $env:CERT_PASSWORD \"$env:SHIP_SIGN_FILE\"",
                 "files": ["target/release/*.exe"], "secrets": ["CERT_PASSWORD"]}
```

What the command needs goes in one secret, `WINDOWS_SIGNING_SECRETS`, as `NAME=value` lines
(or a JSON object); each becomes an environment variable of the signing command only,
masked in the log. `secrets` lists the names it must hold. The caller passes it by name:
`WINDOWS_SIGNING_SECRETS: ${{ secrets.WINDOWS_SIGNING_SECRETS }}`. A cloud service's own
CLI goes in `command` the same way, its credentials in the same secret.

## Linux

Packages are usually unsigned when attached to GitHub Releases; checksums and provenance
cover integrity. Signing matters only for an apt/dnf repository (out of scope for v0).

## iOS and app stores (outline for later)

Only when the user opts in:
- An explicit App ID per app (and per extension) in Certificates, IDs & Profiles.
- Xcode automatic signing for development; Apple Distribution certificate for release.
- An APNs key (.p8) if the app uses push notifications; one per team, reusable.
- TestFlight and App Store uploads via the same App Store Connect API key
  (`xcrun altool` / `xcodebuild -exportArchive` with `-authenticationKey*` options, or
  fastlane).
- Mac App Store: App Sandbox required; apps needing Accessibility or control of other apps
  usually can't qualify. Review approval for each version.
- Microsoft Store: MSIX package, Partner Center account, review approval.
