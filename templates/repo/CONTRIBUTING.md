# Contributing to {{APP_NAME}}

Thanks for helping. This page covers setting up, building, testing, and releasing.
Conventions for the code itself are in [AGENTS.md](AGENTS.md).

## Setup

You need {{PREREQUISITES}}.

```sh
git clone https://github.com/{{OWNER}}/{{REPO}}.git
cd {{REPO}}
{{SETUP_COMMAND}}
```

## Build and run

```sh
{{BUILD_COMMAND}}
{{RUN_COMMAND}}
```

## Test

The same checks CI runs:

```sh
{{CHECK_COMMAND}}
```

One test:

```sh
{{SINGLE_TEST_COMMAND}}
```

## Proposing a change

- Open an issue first for anything larger than a small fix, so we can agree on the approach.
- Keep each pull request to one change, with tests. A bug fix comes with a test that fails
  without it.
<!-- With a CLA: -->
- On your first pull request, a bot asks you to accept the [CLA](CLA.md) with a comment.

## Releasing

Maintainers release from the Actions tab: **Release** → **Run workflow**, with dry run
ticked first to build and check every package, then again unticked. It commits the version,
tags it, and drafts the release with every package and `SHA256SUMS`; publishing the draft
is a person's step. {{RELEASE_DOCS}}
