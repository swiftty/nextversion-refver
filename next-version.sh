#!/usr/bin/env bash
# Compute the next release version.
#
# Environment:
#   BUMP          `breaking` or `update`
#   MINOR_REF     reference version (x.y.z), used when BUMP is `update`
#   FROM          previous release version (x.y.z, TAG_PREFIX allowed)
#   TAG_PREFIX    optional tag prefix (e.g. `v`)
#   GITHUB_OUTPUT optional; when set, `from`, `version` and `tag` are appended

set -euo pipefail

BUMP="${BUMP:-}"
MINOR_REF="${MINOR_REF:-}"
FROM="${FROM:-}"
TAG_PREFIX="${TAG_PREFIX:-}"

SEMVER_RE='^([0-9]+)\.([0-9]+)\.([0-9]+)$'

die() {
  echo "::error::$*" >&2
  exit 1
}

# Accept both `1.2.3` and `v1.2.3`.
if [[ -n "$TAG_PREFIX" && "$FROM" == "$TAG_PREFIX"* ]]; then
  FROM="${FROM#"$TAG_PREFIX"}"
fi

# Fall back to the highest x.y.z tag when `from` is empty.
if [[ -z "$FROM" ]]; then
  git rev-parse --git-dir >/dev/null 2>&1 \
    || die "from is empty and this is not a git repository"

  versions=()
  while IFS= read -r tag; do
    [[ -n "$tag" && "$tag" == "$TAG_PREFIX"* ]] || continue
    version="${tag#"$TAG_PREFIX"}"
    if [[ "$version" =~ $SEMVER_RE ]]; then
      versions+=("$version")
    fi
  done < <(git tag --list)

  if (( ${#versions[@]} > 0 )); then
    FROM="$(printf '%s\n' "${versions[@]}" \
      | sort -t. -k1,1nr -k2,2nr -k3,3nr \
      | head -n 1)"
  else
    FROM="0.0.0"
  fi
fi

if [[ ! "$FROM" =~ $SEMVER_RE ]]; then
  die "from must be x.y.z: '${FROM}'"
fi
major=$((10#${BASH_REMATCH[1]}))
minor=$((10#${BASH_REMATCH[2]}))
patch=$((10#${BASH_REMATCH[3]}))

# Encode MINOR_REF (x.y.z) as x00y00z into MINOR_ENCODED.
minor_from_ref() {
  [[ -n "$MINOR_REF" ]] || die "minor_ref is required"
  if [[ ! "$MINOR_REF" =~ $SEMVER_RE ]]; then
    die "minor_ref must be x.y.z: '${MINOR_REF}'"
  fi
  local ref_major=$((10#${BASH_REMATCH[1]}))
  local ref_minor=$((10#${BASH_REMATCH[2]}))
  local ref_patch=$((10#${BASH_REMATCH[3]}))
  if (( ref_minor > 99 || ref_patch > 99 )); then
    die "minor_ref minor and patch must be 0-99 to be encoded as x00y00z: '${MINOR_REF}'"
  fi
  MINOR_ENCODED=$((ref_major * 10000 + ref_minor * 100 + ref_patch))
}

case "$BUMP" in
  breaking)
    # minor always encodes minor_ref.
    minor_from_ref
    major=$((major + 1))
    minor=$MINOR_ENCODED
    patch=0
    ;;
  update)
    minor_from_ref
    if (( MINOR_ENCODED != minor )); then
      # The reference version changed: move minor and reset patch.
      minor=$MINOR_ENCODED
      patch=0
    else
      # Same reference version: a bug fix or a non-breaking change.
      patch=$((patch + 1))
    fi
    ;;
  *)
    die "unknown bump: '${BUMP}' (expected 'breaking' or 'update')"
    ;;
esac

next="${major}.${minor}.${patch}"
next_tag="${TAG_PREFIX}${next}"

# Refuse to reuse an existing tag when running inside a repository.
if git rev-parse --git-dir >/dev/null 2>&1 \
  && git rev-parse -q --verify "refs/tags/${next_tag}" >/dev/null; then
  die "tag ${next_tag} already exists"
fi

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    echo "from=${FROM}"
    echo "version=${next}"
    echo "tag=${next_tag}"
  } >> "$GITHUB_OUTPUT"
fi

echo "from: ${FROM}"
echo "version: ${next}"
echo "tag: ${next_tag}"
