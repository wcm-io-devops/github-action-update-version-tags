#!/usr/bin/env bash
# Moves the floating "vX" and "vX.Y" tags to the commit of a stable "vX.Y.Z" release tag,
# but only if that release is the latest one within the respective major/minor line.
#
# Environment:
#   RELEASE_TAG  stable release tag, e.g. v1.2.3 (required)
#   REMOTE       git remote to push to (default: origin)
#   GITHUB_REF, GITHUB_SHA, GITHUB_OUTPUT, GITHUB_STEP_SUMMARY  provided by GitHub Actions (optional)

set -euo pipefail

: "${RELEASE_TAG:?RELEASE_TAG is not set}"
remote="${REMOTE:-origin}"
semver_part='(0|[1-9][0-9]*)'

if [[ ! "$RELEASE_TAG" =~ ^v${semver_part}\.${semver_part}\.${semver_part}$ ]]; then
  echo "Ignoring '${RELEASE_TAG}': not a stable vX.Y.Z version tag."
  exit 0
fi
major="v${BASH_REMATCH[1]}"
minor="${major}.${BASH_REMATCH[2]}"

if ! target="$(git rev-parse --verify --quiet "refs/tags/${RELEASE_TAG}^{commit}")"; then
  echo "::error::Tag '${RELEASE_TAG}' does not exist."
  exit 1
fi

# When triggered by the tag push itself, make sure the tag was not moved in the meantime.
# GITHUB_SHA may reference the commit or, for annotated tags, the tag object.
if [[ "${GITHUB_REF:-}" == "refs/tags/${RELEASE_TAG}" && -n "${GITHUB_SHA:-}" \
      && "$target" != "$GITHUB_SHA" && "$(git rev-parse "refs/tags/${RELEASE_TAG}")" != "$GITHUB_SHA" ]]; then
  echo "::error::Tag '${RELEASE_TAG}' points to ${target}, but the workflow was triggered for ${GITHUB_SHA}."
  exit 1
fi

# Latest stable release tag matching the given prefix (e.g. "v1." or "v1.2.").
latest_release() {
  local prefix="$1" regex="$2"
  git tag --list "${prefix}*" | { grep -E "^${regex}$" || true; } | sort -V | tail -n 1
}

refspecs=()
updated=()
summary=()
for floating in "$major" "$minor"; do
  if [[ "$floating" == "$major" ]]; then
    latest="$(latest_release "${major}." "${major}\.${semver_part}\.${semver_part}")"
  else
    latest="$(latest_release "${minor}." "${minor//./\\.}\.${semver_part}")"
  fi

  if [[ "$latest" != "$RELEASE_TAG" ]]; then
    summary+=("\`${floating}\`: unchanged, newer release \`${latest}\` exists")
    continue
  fi
  current="$(git rev-parse --verify --quiet "refs/tags/${floating}^{commit}" || true)"
  if [[ "$current" == "$target" ]]; then
    summary+=("\`${floating}\`: already points to \`${RELEASE_TAG}\`")
    continue
  fi
  refspecs+=("+${target}:refs/tags/${floating}")
  updated+=("$floating")
  summary+=("\`${floating}\`: moved to \`${RELEASE_TAG}\` (${target:0:7})")
done

if (( ${#refspecs[@]} )); then
  git push --atomic "$remote" "${refspecs[@]}"
fi

for line in "${summary[@]}"; do
  echo "${line//\`/}"
done
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  {
    echo "### Version tags for \`${RELEASE_TAG}\`"
    printf -- '- %s\n' "${summary[@]}"
  } >> "$GITHUB_STEP_SUMMARY"
fi
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  echo "updated-tags=${updated[*]:-}" >> "$GITHUB_OUTPUT"
fi
