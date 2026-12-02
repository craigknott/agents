#!/bin/sh

set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
repo_root=$(CDPATH= cd -- "${script_dir}/.." && pwd -P)

if ! command -v node >/dev/null 2>&1; then
  printf '%s\n' 'node is required for the C4 architecture checks' >&2
  exit 1
fi

test_root=$(mktemp -d "${TMPDIR:-/tmp}/c4-architecture-test.XXXXXX")
trap 'rm -rf "${test_root}"' EXIT HUP INT TERM

if ! node --test --test-reporter=tap "${repo_root}"/tests/c4/*.test.mjs >"${test_root}/tap.txt" 2>&1; then
  cat "${test_root}/tap.txt" >&2
  printf '%s\n' 'C4 architecture unit tests failed' >&2
  exit 1
fi

passed=$(sed -n 's/^# pass \([0-9][0-9]*\)$/\1/p' "${test_root}/tap.txt")
failed=$(sed -n 's/^# fail \([0-9][0-9]*\)$/\1/p' "${test_root}/tap.txt")
if [ -z "${passed}" ] || [ "${passed}" -eq 0 ] || [ "${failed:-1}" -ne 0 ]; then
  cat "${test_root}/tap.txt" >&2
  printf '%s\n' 'C4 architecture unit tests reported no passes or some failures' >&2
  exit 1
fi

printf '%s\n' "C4 architecture checks passed: ${passed} node tests for validation, view and flow derivation, safe embedding, determinism, self-contained output, and CLI exit codes."
