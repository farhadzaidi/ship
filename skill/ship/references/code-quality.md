# Phase 3: Code quality (optional)

A review pass over the code before it goes out, so the first release isn't also the first
time anyone reads it as a whole. Ask whether the user wants it. Default: yes for a project
that will take outside contributions or that grew quickly; offer to skip it for a small
tool or a project with an established review habit.

## Start from the project's own conventions

Before proposing any rule, read what the project already says and does, and let it win:

- `AGENTS.md`, `CLAUDE.md`, `CONTRIBUTING.md`, style guides under `docs/`.
- Linter and formatter configs (`.editorconfig`, `clippy.toml`, `rustfmt.toml`,
  `.eslintrc*`, `ruff.toml`/`pyproject.toml`, `.golangci.yml`, …) and what CI enforces.
- The patterns most of the code already follows (naming, error types, test layout).

Where the checklist below disagrees with the project, the project's way stands; mention
the difference once, don't relitigate it.

## The default checklist

A starting point, for the user to adapt (drop, reword, or add rules) before the review:

- **No magic strings or numbers.** Names, paths, keys, limits, and timeouts are named
  constants with one home, not repeated literals.
- **Small, single-purpose files and modules.** A file does one thing its name says; split
  ones that grew several jobs.
- **Index and barrel files only re-export.** `index.ts`, `mod.rs`, `__init__.py` and the
  like hold no logic of their own.
- **Typed errors with messages for people.** Errors are distinct types (or variants), and
  the message a user sees says what happened and what to do about it; diagnostics go to
  logs, not to the user.
- **No swallowed errors.** Every caught error is handled, returned, or logged with
  context; no empty `catch`, `except: pass`, or ignored `Result`.
- **Comments explain why.** Not what the next line does, and never change history ("was
  X", "fixed Y"); that's what commit messages are for.
- **Tests named as sentences** that state the behaviour: `refuses_a_tag_that_exists`,
  `"keeps settings unless asked"`.
- **A bug fix comes with a test that failed before it.** Write the test first, watch it
  fail, then fix.
- **No test-only branches in shipped code.** No `if testing`, no hidden flags for tests;
  tests reach in through configuration, injected dependencies, or environment variables
  the program documents.

## How the pass runs

1. **Plan first.** Agree on the checklist and the scope (whole repository, or the parts
   that ship). Run the project's linters and tests first; their findings come first.
2. **Propose findings, change nothing.** One list grouped by rule, each with the file,
   the line, and the suggested change. Where a fix is large (a file split, a new error
   type), say so. Spread a large codebase over subagents by folder if the agent can, each
   with the checklist and a narrow brief.
3. **The user approves** which findings to fix, and which to leave (note those so the next
   pass doesn't raise them again).
4. **Fix in reviewable rounds.** One rule or one area per round, each a commit the user
   can read on its own, with the tests passing after each. Behaviour doesn't change in a
   cleanup round; a bug found along the way gets its own round with a failing test first.
5. **Summarize** what changed and what was left, and offer to write the agreed rules into
   the project's `AGENTS.md` or `CONTRIBUTING.md` so they hold after the release.
