#!/bin/sh

set -u

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
repo_root=$(CDPATH= cd -- "${script_dir}/.." && pwd -P)
cd "${repo_root}" || exit 1

all_stages='syntax tests whitespace shellcheck actionlint'
status=0

group_start() {
  if [ "${GITHUB_ACTIONS:-}" = true ]; then
    printf '::group::%s\n' "$1"
  else
    printf '==> %s\n' "$1"
  fi
}

group_end() {
  if [ "${GITHUB_ACTIONS:-}" = true ]; then
    printf '%s\n' '::endgroup::'
  fi
}

fail() {
  if [ "${GITHUB_ACTIONS:-}" = true ]; then
    printf '::error::%s\n' "$1"
  else
    printf 'FAIL: %s\n' "$1" >&2
  fi
  status=1
}

require_tool() {
  if command -v "$1" >/dev/null 2>&1; then
    return 0
  fi
  fail "$1 is not installed"
  return 1
}

run_syntax() {
  for f in scripts/*.sh tests/*.sh tests/behavior/*.sh tests/toolchain/*.sh skills/*/assets/*.sh; do
    sh -n "$f" || fail "shell syntax: $f"
  done
}

run_tests() {
  for t in tests/*.sh; do
    group_start "$t"
    sh "$t" || fail "$t"
    group_end
  done
}

run_whitespace() {
  git diff --check "$(git hash-object -t tree /dev/null)" || fail 'whitespace errors in tracked files'
}

run_shellcheck() {
  require_tool shellcheck || return 0
  shellcheck -S warning scripts/*.sh tests/*.sh tests/behavior/*.sh tests/toolchain/*.sh skills/*/assets/*.sh \
    tests/fixtures/formal/stubs/* || fail shellcheck
}

run_actionlint() {
  require_tool actionlint || return 0
  actionlint .github/workflows/check.yml skills/formal-verification/assets/formal-verification.yml || fail actionlint
}

if [ "$#" -eq 0 ]; then
  set -- ${all_stages}
fi

for stage in "$@"; do
  case ${stage} in
    syntax | tests | whitespace | shellcheck | actionlint) ;;
    *)
      printf 'Unknown stage: %s\nUsage: sh scripts/verify.sh [%s]\n' "${stage}" "$(printf '%s' "${all_stages}" | tr ' ' '|')" >&2
      exit 2
      ;;
  esac
done

for stage in "$@"; do
  group_start "${stage}"
  "run_${stage}"
  group_end
done

if [ "${status}" -eq 0 ]; then
  printf 'Verify passed: %s\n' "$*"
fi
exit "${status}"
