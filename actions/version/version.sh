#!/bin/bash
# Works out the version a release run builds, and how it gets there.
#
# On a tag (a release started by pushing <tag-prefix><version>): the version is the tag's,
# and the version files, when given, must already hold it.
# Otherwise: the next version, from VERSION when set (exact), else BUMP (patch, minor,
# major, or none) applied to the current one. The current version is the first version
# file's, or with no version files the newest <tag-prefix>X.Y.Z tag's (0.0.0 when none).
# A real release (not a dry run) also needs an allowed branch and a tag that doesn't exist,
# unless REPLACE is true: then an existing tag is taken over, for a version nobody uses yet.
#
# Writes the new version into the version files of this checkout and outputs the change as
# a base64 patch, for the build jobs to apply and the release job to commit.
#
# Env: FILES, BUMP, VERSION, TAG_PREFIX, DRY_RUN, REPLACE, RELEASE_BRANCHES, DEFAULT_BRANCH, and
# GitHub's GITHUB_REF_TYPE, GITHUB_REF_NAME, GITHUB_OUTPUT. Runs in the repository's root.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
version_py() { python3 "$here/version.py" --files "$FILES" "$@"; }
fail() { echo "::error::$*"; exit 1; }
out() { echo "$1=$2" >>"$GITHUB_OUTPUT"; }
semver='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z.-]+)?$'

has_files=0
[[ -n "$(grep -v '^[[:space:]]*\(#.*\)\{0,1\}$' <<<"${FILES:-}" || true)" ]] && has_files=1
BUMP="${BUMP:-none}"
VERSION="${VERSION:-}"
VERSION="${VERSION#"$TAG_PREFIX"}"

# The newest X.Y.Z tag with the prefix, for projects without version files.
latest_tag_version() {
    git ls-remote --tags --refs origin "refs/tags/$TAG_PREFIX*" 2>/dev/null |
        sed "s|.*refs/tags/$TAG_PREFIX||" | grep -E "$semver" |
        python3 -c '
import sys
sys.path.insert(0, sys.argv[1])
from functools import cmp_to_key
from version import compare
found = sorted((line.strip() for line in sys.stdin if line.strip()), key=cmp_to_key(compare))
print(found[-1] if found else "0.0.0")' "$here"
}

remote_tag_exists() {
    [[ -n "$(git ls-remote --tags --refs origin "refs/tags/$1" 2>/dev/null)" ]]
}

mode=next
previous=""
if [[ "${GITHUB_REF_TYPE:-}" == tag ]]; then
    mode=tag
    [[ "$GITHUB_REF_NAME" == "$TAG_PREFIX"* ]] || fail "The tag $GITHUB_REF_NAME doesn't start with $TAG_PREFIX."
    version="${GITHUB_REF_NAME#"$TAG_PREFIX"}"
    [[ "$version" =~ $semver ]] || fail "The tag $GITHUB_REF_NAME isn't $TAG_PREFIX followed by a version like 1.2.3."
    [[ -z "$VERSION" && "$BUMP" == none ]] ||
        fail "A run on a tag releases the tag's version; bump and version are for runs on a branch."
    if ((has_files)); then
        problem="$(version_py check --expect "$version" 2>&1 >/dev/null)" ||
            fail "The tag $GITHUB_REF_NAME doesn't match the version files: ${problem#error: }"
    fi
    previous="$version"
else
    if ((has_files)); then
        previous="$(version_py check 2>&1)" || fail "${previous#error: }"
        version="$(version_py next --bump "$BUMP" --version "$VERSION" 2>&1)" || fail "${version#error: }"
    else
        previous="$(latest_tag_version)"
        if [[ -n "$VERSION" ]]; then
            version="$VERSION"
        elif [[ "$BUMP" == none ]]; then
            fail "With no version files, give a bump or a version: there's no version to release otherwise."
        else
            version="$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); from version import bump; print(bump(sys.argv[2], sys.argv[3]))' \
                "$here" "$previous" "$BUMP" 2>&1)" || fail "Can't bump $previous: ${version##*: }"
        fi
        [[ "$version" =~ $semver ]] || fail "'$version' isn't a version like 1.2.3."
    fi

    if [[ "$DRY_RUN" != true ]]; then
        [[ "${GITHUB_REF_TYPE:-}" == branch ]] || fail "A release runs on a branch or a tag; run it as a dry run otherwise."
        allowed=0
        [[ "$GITHUB_REF_NAME" == "$DEFAULT_BRANCH" ]] && allowed=1
        while IFS= read -r pattern; do
            pattern="${pattern#"${pattern%%[![:space:]]*}"}"
            pattern="${pattern%"${pattern##*[![:space:]]}"}"
            [[ -z "$pattern" ]] && continue
            # shellcheck disable=SC2053 # a glob on purpose
            [[ "$GITHUB_REF_NAME" == $pattern ]] && allowed=1
        done <<<"${RELEASE_BRANCHES:-}"
        ((allowed)) || fail "Releases are made from $DEFAULT_BRANCH${RELEASE_BRANCHES:+ or release-branches}, not $GITHUB_REF_NAME. Run it there, or as a dry run."
    fi
fi

tag="$TAG_PREFIX$version"
prerelease=false
[[ "$version" == *-* ]] && prerelease=true

replacing=false
if [[ "$mode" == next ]] && remote_tag_exists "$tag"; then
    if [[ "${REPLACE:-false}" == true ]]; then
        replacing=true
        echo "::warning::The tag $tag already exists; this release replaces it and its release once every build passes."
    elif [[ "$DRY_RUN" == true ]]; then
        echo "::warning::The tag $tag already exists; a real release of $version would stop here."
    else
        fail "The tag $tag already exists, so $version is released already. Bump, or give a newer version."
    fi
fi

patch=""
if [[ "$mode" == next ]] && ((has_files)) && [[ "$version" != "$previous" ]]; then
    result="$(version_py set "$version" 2>&1)" || fail "${result#error: }"
    patch="$(git diff --binary | base64 | tr -d '\n')"
fi

out version "$version"
out tag "$tag"
out previous "$previous"
out prerelease "$prerelease"
out mode "$mode"
out sha "$(git rev-parse HEAD)"
out patch "$patch"
out replacing "$replacing"
if [[ "$mode" == tag ]]; then
    echo "Version $version, from the tag $tag."
elif [[ "$version" == "$previous" ]]; then
    echo "Version $version, as the version files hold it (tag $tag)."
else
    echo "Version $version, up from $previous (tag $tag)."
    git --no-pager diff --stat
fi
