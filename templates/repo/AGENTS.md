# {{APP_NAME}}: notes for working on it

For anyone changing this repository, with or without a coding agent. Setup, build, test,
and release steps are in [CONTRIBUTING.md](CONTRIBUTING.md); this page holds the rules.

## Layout

- `{{SOURCE_DIR}}`: {{WHAT_IT_HOLDS}}
- `packaging/`: installer configs and images, used by the release workflow.
- `tools/`: scripts for development and release.

## Commands

```sh
{{CHECK_COMMAND}}       # everything CI checks; run it before every commit
```

## Conventions

<!-- Adapt to the project; drop what doesn't apply. -->

- Named constants with one home; no repeated literal strings or numbers.
- Small files with one job each; index and barrel files only re-export.
- Errors are typed; messages a user sees say what happened and what to do. Diagnostics go
  to the logs.
- No swallowed errors.
- Comments explain why, never the change history.
- Tests are named as sentences. A bug fix starts with a test that fails.
- No test-only branches in shipped code.

## Don't

- Commit secrets, personal paths, or machine names.
- Start a real release or publish one; dry runs only, unless a maintainer asks.
