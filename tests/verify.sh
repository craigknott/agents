#!/bin/sh

set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
repo_root=$(CDPATH= cd -- "${script_dir}/.." && pwd -P)

expect_usage_error() {
  if sh "${repo_root}/scripts/verify.sh" "$@" >/dev/null 2>&1; then
    printf 'verify.sh accepted invalid stages: %s\n' "$*" >&2
    exit 1
  else
    code=$?
  fi
  if [ "${code}" -ne 2 ]; then
    printf 'verify.sh exited %s instead of 2 for: %s\n' "${code}" "$*" >&2
    exit 1
  fi
}

expect_usage_error bogus
expect_usage_error 'syntax tests'
expect_usage_error syntax 'whitespace shellcheck'
expect_usage_error ''

sh "${repo_root}/scripts/verify.sh" syntax >/dev/null

printf '%s\n' 'Verify script checks passed for stage validation.'
