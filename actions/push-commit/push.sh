#!/bin/bash
# Commits what's staged and pushes it to the current branch. A refused push is retried after
# fetching and rebasing onto the branch, waiting DELAY seconds before the second attempt and
# twice as long before each one after. If the branch already holds the change, nothing is
# pushed.
#
# Env: MESSAGE, ATTEMPTS, DELAY, and git's GIT_AUTHOR_* and GIT_COMMITTER_*. Runs in the
# checkout. Outputs pushed=true or false.
set -euo pipefail

fail() { echo "::error::$*"; exit 1; }
out() { echo "$1=$2" >>"${GITHUB_OUTPUT:-/dev/null}"; }
attempts="${ATTEMPTS:-5}"
delay="${DELAY:-5}"
[[ "$attempts" =~ ^[1-9][0-9]*$ ]] || fail "attempts is '$attempts'; give a whole number above 0."
[[ "$delay" =~ ^[0-9]+$ ]] || fail "delay is '$delay'; give a whole number of seconds."
branch="$(git symbolic-ref --quiet --short HEAD)" || fail "The checkout isn't on a branch."

if git diff --cached --quiet; then
    echo "Nothing staged, so nothing to push."
    out pushed false
    exit 0
fi
git commit --quiet -m "$MESSAGE"

attempt=1
wait="$delay"
until git push --quiet origin "HEAD:refs/heads/$branch"; do
    ((attempt < attempts)) || fail "Couldn't push to $branch after $attempts attempts."
    echo "::warning::The push to $branch was refused, likely because another push got there first. Rebasing and trying again in ${wait}s."
    sleep "$wait"
    git fetch --quiet origin "$branch"
    if ! git rebase --quiet "origin/$branch"; then
        git rebase --abort || true
        fail "The change conflicts with what was pushed to $branch meanwhile."
    fi
    if [[ "$(git rev-parse HEAD)" == "$(git rev-parse "origin/$branch")" ]]; then
        echo "$branch already holds this change."
        out pushed false
        exit 0
    fi
    attempt=$((attempt + 1))
    wait=$((wait * 2))
done
echo "Pushed to $branch."
out pushed true
