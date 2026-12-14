# Phase 2: Readiness audit and repository files

Run the checks below, in parallel where the agent can (as subagents or separate tasks, each
with a narrow brief), otherwise one after another. They **report only**: findings with file paths and a suggested fix. Nothing changes until the user says
which fixes to apply.

Ask first: anything off limits (folders, history rewrites), and whether the repository is
or will be public. Then ask which repository files the project wants (a license, a privacy
policy, a CLA, contributing notes, agent notes); [repo-files.md](repo-files.md) has the
license decision guide and the templates, and the checks below cover the ones it has.

## The checks

1. **Personal info and secrets, in code and in git history.**
   - Working tree: API keys, tokens, private keys, `.p12`/`.p8`/`.pem` files, passwords,
     personal emails, home-directory paths (`/Users/<name>`, `/home/<name>`), machine
     names, internal hostnames.
   - History: `git log -p --all` searched for the same patterns, and
     `git log --all --format='%an <%ae>' | sort -u` for author identities the user may
     not want public (suggest a noreply email if so).
   - If something sensitive is in history: report it, and explain the options (rotate the
     secret first; rewriting history with `git filter-repo` needs force-pushes and the
     user's explicit decision). Never rewrite history unasked.
2. **License.** A license file exists; the same license is named in package manifests,
   package metadata (deb/rpm/cask), and the README. Third-party assets (fonts, icons) have
   their licenses included, and bundled dependencies have generated, packaged notices
   ([repo-files.md](repo-files.md#third-party-notices)). If there's none yet, or the user is unsure, go through the
   decision guide in [repo-files.md](repo-files.md) before the repository goes public.
3. **Privacy policy**, if the app touches personal data, the network, or a store requires
   one. It must match what the code actually does (telemetry, update checks, crash reports).
4. **CLA / CONTRIBUTING.** Consistent with each other and the license; CI that enforces a
   CLA points at the right document. A CLA bot that runs as a workflow (for example
   `contributor-assistant/github-action`) needs the `pull_request_target` trigger, so it can
   comment on and record signatures for pull requests from forks. GitHub blocks that trigger
   on public repositories unless an Actions policy allows it, and the workflow then ends in
   "startup failure" with no logs. Check for an existing policy with
   `gh api -H "X-GitHub-Api-Version: 2026-03-10" repos/OWNER/REPO/actions/policies`; with the
   user's OK, create one that allows the trigger for that workflow file only:
   ```sh
   gh api -X POST -H "X-GitHub-Api-Version: 2026-03-10" repos/OWNER/REPO/actions/policies --input - <<'JSON'
   {"name": "Allow the CLA workflow's pull_request_target", "enforcement": "active",
    "conditions": {"workflow_path": {"include": [".github/workflows/cla.yml"], "exclude": []}},
    "rules": [{"type": "restrict_action_events",
               "parameters": {"allowed_events": ["pull_request_target", "issue_comment"]}}]}
   JSON
   ```
   This is safe only while the workflow never checks out or runs the pull request's code.
   Pin the CLA action to a full commit SHA, since it runs with write access.
   `contributor-assistant/github-action` (v2.6.1) fails its very first run on a repository
   whose signatures file doesn't exist yet: it creates the file and then fails the check even
   when every committer is on the allowlist. Create the file first (`{"signedContributors": []}`
   at its `path-to-signatures` on its `branch`), or re-run that first check once. The hosted
   CLA Assistant app is an alternative that needs no workflow or policy. A new CLA starts
   from `$SHIP_ROOT/templates/repo/CLA.md` and `$SHIP_ROOT/templates/workflows/cla.yml`.
5. **README accuracy.** Every command runs; every file name matches what CI produces;
   install steps match the chosen channels; links resolve. Here, propose only the smallest
   edits that make it correct; never add sections, badges, or marketing. Restructuring the
   README belongs to the docs phase, if the user chose it.
6. **Tests and lint green.** Run the project's checks (or read CI results). List failures.
7. **Version in one place.** Find every copy of the version (manifests, lock files, plists,
   package.json, metadata). Each becomes a line of the release workflow's `version-files`,
   which bumps them all and checks they agree; a test in the project that they match is
   still worth having for hand edits.
8. **Dead code.** Unused files, scripts, feature flags, test-only branches in shipped code.
9. **Repository hygiene.** `.gitignore` covers build output; no large binaries committed by
   mistake; no stray debug files; default branch name; workflow files pin every action from
   another repository to a full commit SHA with its version as a comment.
10. **Unused secrets and variables.** `gh secret list` and `gh variable list` (names only)
    against what workflows reference. Report unused or missing ones.

## Output

One combined report grouped by severity: **must fix before release**, **should fix**,
**nice to have**. For each: what, where, suggested fix. Ask which to apply.
