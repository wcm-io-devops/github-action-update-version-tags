#!/usr/bin/env bash
# Tests update-version-tags.sh against a local bare repository as remote.
set -euo pipefail

script="$(cd "$(dirname "$0")/.." && pwd)/update-version-tags.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failures=0

git init --quiet --bare "$work/remote.git"
git init --quiet "$work/repo"
cd "$work/repo"
git config user.name test
git config user.email test@example.com
git config commit.gpgsign false
git config tag.gpgsign false
git remote add origin "$work/remote.git"

# Creates a commit with a release tag and pushes it.
release() {
  git commit --quiet --allow-empty -m "$1"
  git tag "$1"
  git push --quiet origin HEAD:refs/heads/main "refs/tags/$1"
}

# Runs the script for a tag, with the local tags synced from the remote first (like a fresh checkout).
run() {
  git fetch --quiet --force origin '+refs/tags/*:refs/tags/*'
  GITHUB_REF="" GITHUB_SHA="" GITHUB_OUTPUT="" GITHUB_STEP_SUMMARY="" RELEASE_TAG="$1" bash "$script" > "$work/out.log" 2>&1
}

remote_tag() {
  git --git-dir="$work/remote.git" rev-parse --verify --quiet "refs/tags/$1^{commit}" || echo "<none>"
}

# expect <floating tag> <release tag or "<none>">
expect() {
  local actual expected
  actual="$(remote_tag "$1")"
  expected="$( [[ "$2" == "<none>" ]] && echo "<none>" || remote_tag "$2")"
  if [[ "$actual" == "$expected" ]]; then
    echo "  ok: $1 -> $2"
  else
    echo "  FAIL: $1 expected at $2"
    failures=$((failures + 1))
  fi
}

echo "first release creates major and minor tags"
release v1.0.0; run v1.0.0
expect v1 v1.0.0; expect v1.0 v1.0.0

echo "minor release moves major tag and creates new minor tag"
release v1.1.0; run v1.1.0
expect v1 v1.1.0; expect v1.1 v1.1.0; expect v1.0 v1.0.0

echo "patch release of older minor line does not move major tag"
release v1.0.1; run v1.0.1
expect v1 v1.1.0; expect v1.0 v1.0.1; expect v1.1 v1.1.0

echo "new major release does not touch previous major"
release v2.0.0; run v2.0.0
expect v2 v2.0.0; expect v2.0 v2.0.0; expect v1 v1.1.0

echo "patch release of older major moves its tags"
release v1.1.1; run v1.1.1
expect v1 v1.1.1; expect v1.1 v1.1.1; expect v2 v2.0.0

echo "versions are compared numerically (v1.10.0 > v1.9.0)"
release v1.9.0; run v1.9.0
release v1.10.0; run v1.10.0
release v1.9.1; run v1.9.1
expect v1 v1.10.0; expect v1.9 v1.9.1; expect v1.10 v1.10.0

echo "prerelease and non-version tags are ignored"
release v3.0.0-rc.1; run v3.0.0-rc.1
release v03.0.0; run v03.0.0
expect v3 "<none>"; expect v3.0 "<none>"

echo "re-running is a no-op"
run v2.0.0
expect v2 v2.0.0
if ! grep -q "already points" "$work/out.log"; then echo "  FAIL: expected no-op message"; failures=$((failures + 1)); fi

echo "fails if release tag does not point to the triggering commit"
if GITHUB_REF=refs/tags/v2.0.0 GITHUB_SHA=0000000000000000000000000000000000000000 RELEASE_TAG=v2.0.0 \
    GITHUB_OUTPUT="" GITHUB_STEP_SUMMARY="" bash "$script" > "$work/out.log" 2>&1; then
  echo "  FAIL: expected error"; failures=$((failures + 1))
else
  echo "  ok: failed as expected"
fi

echo "accepts triggering commit or annotated tag object as GITHUB_SHA"
git commit --quiet --allow-empty -m v2.0.1
git tag -a -m v2.0.1 v2.0.1
git push --quiet origin HEAD:refs/heads/main refs/tags/v2.0.1
for sha in "$(git rev-parse 'v2.0.1^{commit}')" "$(git rev-parse v2.0.1)"; do
  if GITHUB_REF=refs/tags/v2.0.1 GITHUB_SHA="$sha" RELEASE_TAG=v2.0.1 \
      GITHUB_OUTPUT="" GITHUB_STEP_SUMMARY="" bash "$script" > "$work/out.log" 2>&1; then
    echo "  ok: accepted ${sha:0:7}"
  else
    echo "  FAIL: rejected ${sha:0:7}"; cat "$work/out.log"; failures=$((failures + 1))
  fi
done
expect v2 v2.0.1; expect v2.0 v2.0.1

echo "fails for unknown tag"
if run v9.9.9; then echo "  FAIL: expected error"; failures=$((failures + 1)); else echo "  ok: failed as expected"; fi

echo "writes output and summary"
release v2.1.0
git fetch --quiet --force origin '+refs/tags/*:refs/tags/*'
RELEASE_TAG=v2.1.0 GITHUB_OUTPUT="$work/output" GITHUB_STEP_SUMMARY="$work/summary" bash "$script" > /dev/null
if grep -qx "updated-tags=v2 v2.1" "$work/output" && grep -q "v2.1" "$work/summary"; then
  echo "  ok"
else
  echo "  FAIL: output: $(cat "$work/output")"; failures=$((failures + 1))
fi

if (( failures )); then
  echo "${failures} test(s) failed"
  exit 1
fi
echo "All tests passed"
