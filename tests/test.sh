#!/usr/bin/env bash
# Run the action script against a few scenarios.
#
#   bash tests/test.sh

set -uo pipefail

ACTION_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="${ACTION_DIR}/next-version.sh"

failures=0
tmp_root="$(mktemp -d "${TMPDIR:-/tmp}/nextversion-tests.XXXXXX")"
trap 'rm -rf "$tmp_root"' EXIT

# init_repo <dir>: an empty repository with one commit, so tags can be created
init_repo() {
  git -C "$1" init -q
  git -C "$1" -c user.name=test -c user.email=test@example.com \
    commit -q --allow-empty -m init
}

# indent <text>: prefix every line with spaces
indent() {
  local line
  while IFS= read -r line; do
    printf '         %s\n' "$line"
  done <<< "$1"
}

# run_case <name> <expected next tag> <repo: yes|no> [TAG...] -- <BUMP> <MINOR_REF> <FROM> [TAG_PREFIX]
run_case() {
  local name="$1" expected="$2" with_repo="$3"
  shift 3
  local tags=()
  while [[ "$1" != "--" ]]; do
    tags+=("$1")
    shift
  done
  shift # --

  local BUMP="$1" MINOR_REF="$2" FROM="$3" TAG_PREFIX="${4:-}"

  local dir
  dir="${tmp_root}/$(echo "$name" | tr ' /' '__')"
  mkdir -p "$dir"
  if [[ "$with_repo" == yes ]]; then
    init_repo "$dir"
    local tag
    for tag in "${tags[@]:-}"; do
      [[ -n "$tag" ]] && git -C "$dir" tag "$tag"
    done
  fi

  local output_file="${dir}/output"
  : > "$output_file"

  local actual status
  actual="$(
    cd "$dir" && \
    BUMP="$BUMP" MINOR_REF="$MINOR_REF" FROM="$FROM" TAG_PREFIX="$TAG_PREFIX" \
      GITHUB_OUTPUT="$output_file" bash "$SCRIPT" 2>&1
  )"
  status=$?

  if [[ $status -eq 0 ]] && grep -qx "tag=${expected}" "$output_file"; then
    echo "ok   - ${name}"
  else
    failures=$((failures + 1))
    echo "FAIL - ${name}"
    echo "       expected tag=${expected}"
    echo "       output:"
    sed 's/^/         /' "$output_file"
    indent "$actual"
  fi
}

# expect_error <name> <pattern> -- <BUMP> <MINOR_REF> <FROM> [TAG_PREFIX]
expect_error() {
  local name="$1" pattern="$2"
  shift 2
  [[ "$1" == "--" ]] && shift

  local dir
  dir="${tmp_root}/$(echo "$name" | tr ' /' '__')"
  mkdir -p "$dir"

  local actual status
  actual="$(
    cd "$dir" && \
    BUMP="$1" MINOR_REF="$2" FROM="$3" TAG_PREFIX="${4:-}" bash "$SCRIPT" 2>&1
  )"
  status=$?

  if [[ $status -ne 0 ]] && grep -q "$pattern" <<< "$actual"; then
    echo "ok   - ${name}"
  else
    failures=$((failures + 1))
    echo "FAIL - ${name}"
    echo "       expected a failure matching: ${pattern}"
    indent "$actual"
  fi
}

# breaking: major + 1, minor = x00y00z of minor_ref, patch reset
run_case 'breaking' '2.40100.0' no -- breaking 4.1.0 1.40100.7
# breaking: minor is rebuilt from minor_ref even if it was something else
run_case 'breaking replaces minor' '3.40100.0' no -- breaking 4.1.0 2.2.3

# update: reference version changed -> minor = x00y00z, patch = 0
run_case 'update new ref' '1.40200.0' no -- update 4.2.0 1.40100.3
# update: same reference version -> patch + 1
run_case 'update same ref' '1.40100.4' no -- update 4.1.0 1.40100.3
# update: reference version unchanged but patch is zero
run_case 'update same ref from zero' '1.40100.1' no -- update 4.1.0 1.40100.0

# leading zeros are normalized
run_case 'leading zeros' '1.40100.2' no -- update 4.1.0 1.040100.1

# tag prefix: accepted on `from` and added to `tag`
run_case 'tag prefix' 'v2.40100.0' no -- breaking 4.1.0 v1.40100.5 v

# from is derived from the highest tag when empty
run_case 'from latest tag' '3.40100.0' yes 1.2.3 2.0.0 1.10.0 -- breaking 4.1.0 ''
# ... with a prefix (numeric sort, non matching tags are ignored)
run_case 'from latest tag with prefix' 'v2.40100.0' yes 1.2.3 v1.10.0 9.9.9 v1.2.3 -- breaking 4.1.0 '' v

# no tags at all -> 0.0.0
run_case 'no tags' '1.40100.0' yes -- breaking 4.1.0 ''

# errors
expect_error 'unknown bump' 'unknown bump' -- minor 4.1.0 1.2.3
expect_error 'missing minor_ref' 'minor_ref is required' -- breaking '' 1.2.3
expect_error 'invalid minor_ref' 'minor_ref must be' -- update 4.1 1.2.3
expect_error 'ref minor too large' 'must be 0-99' -- update 4.100.0 1.2.3
expect_error 'invalid from' 'from must be' -- breaking 4.1.0 1.2

# existing tag check needs a repo with the tag
dir="${tmp_root}/existing_tag"
mkdir -p "$dir"
init_repo "$dir"
git -C "$dir" tag '2.40100.0'
if (cd "$dir" && BUMP=breaking MINOR_REF=4.1.0 FROM=1.0.0 bash "$SCRIPT") >/dev/null 2>&1; then
  failures=$((failures + 1))
  echo 'FAIL - existing tag in repo'
else
  echo 'ok   - existing tag in repo'
fi

echo
if (( failures > 0 )); then
  echo "${failures} test(s) failed"
  exit 1
fi
echo 'all tests passed'
