#!/bin/sh

set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
repo_root=$(CDPATH= cd -- "${script_dir}/../.." && pwd -P)
runner=${FORMAL_RUNNER:-"${repo_root}/skills/formal-verification/assets/verify.sh"}
fixtures="${repo_root}/tests/fixtures/formal"

for required in java lake curl; do
  if ! command -v "${required}" >/dev/null 2>&1; then
    printf 'This test runs the real tools and needs %s on PATH (java 17+, lake from elan, and curl).\n' "${required}" >&2
    exit 1
  fi
done

runner_shell=$(command -v "${FORMAL_TEST_SHELL:-sh}")

work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT HUP INT TERM

project="${work}/project"
mkdir -p "${project}/formal"
cp "${runner}" "${project}/formal/verify.sh"
cp -R "${fixtures}/tla" "${fixtures}/alloy" "${fixtures}/lean" "${project}/formal/"

failed=0

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  failed=1
}

run_manifest() {
  label=$1
  printf '\n=== %s ===\n' "${label}"
  printf '%s\n' "$2" >"${project}/formal/checks"
  sed 's/^/manifest| /' "${project}/formal/checks"
  rc=0
  (cd "${project}" && "${runner_shell}" formal/verify.sh) >"${work}/out" 2>&1 || rc=$?
  cat "${work}/out"
  printf 'exit status: %s\n' "${rc}"
}

expect_status() {
  if ! grep -Eq "^$1 +$2 +$3 " "${work}/out"; then
    fail "expected $1 for $2 $3"
  fi
}

pass_manifest='tla formal/tla/Lock.tla pass
tla formal/tla/Lock.tla pass formal/tla/LockSymmetry.cfg
tla formal/tla/LockBug.tla violation
tla formal/tla/LockNoFair.tla violation
tla formal/tla/Lock.tla violation formal/tla/LockWitness.cfg
tla formal/tla/Term.tla violation formal/tla/TermWitness.cfg
tla formal/tla/Term.tla violation formal/tla/TermInitial.cfg
tla formal/tla/Term.tla violation formal/tla/TermAction.cfg
alloy formal/alloy/Chain.als pass
alloy formal/alloy/Door.als pass
alloy formal/alloy/ChainBug.als violation
alloy formal/alloy/ChainVacuous.als violation
lean formal/lean/proof-ok pass
lean formal/lean/proof-sorry violation
lean formal/lean/proof-axiom violation
lean formal/lean/proof-axiom-unaudited violation
lean formal/lean/proof-unsafe violation
lean formal/lean/proof-error violation'

flipped_manifest=$(printf '%s\n' "${pass_manifest}" |
  sed 's/ pass$/ PASS_TO_VIOLATION/; s/ violation$/ VIOLATION_TO_PASS/; s/ pass \(formal\)/ PASS_TO_VIOLATION \1/; s/ violation \(formal\)/ VIOLATION_TO_PASS \1/' |
  sed 's/PASS_TO_VIOLATION/violation/; s/VIOLATION_TO_PASS/pass/')

run_manifest 'correct models pass, planted bugs and witnesses are expected violations' "${pass_manifest}"
if [ "${rc}" -ne 0 ]; then
  fail "the expectations manifest exited ${rc}, expected 0"
fi
if [ "$(grep -c '^PASS ' "${work}/out")" -ne 18 ]; then
  fail 'expected 18 PASS lines'
fi

run_manifest 'every expectation flipped, so every check must FAIL' "${flipped_manifest}"
if [ "${rc}" -ne 1 ]; then
  fail "the flipped manifest exited ${rc}, expected 1"
fi
if [ "$(grep -c '^FAIL ' "${work}/out")" -ne 18 ]; then
  fail 'expected 18 FAIL lines'
fi
if grep -Eq '^(PASS|ERROR) ' "${work}/out"; then
  fail 'a flipped check was not a plain FAIL'
fi

run_manifest 'broken inputs are errors or failures, never expected violations' 'tla formal/tla/Broken.tla violation
tla formal/tla/Broken.tla pass
alloy formal/alloy/Broken.als violation
alloy formal/alloy/ChainNoExpect.als pass
alloy formal/alloy/ChainNoExpect.als violation'
if [ "${rc}" -ne 1 ]; then
  fail "the broken-input manifest exited ${rc}, expected 1"
fi
expect_status ERROR tla formal/tla/Broken.tla
expect_status ERROR alloy formal/alloy/Broken.als
expect_status FAIL alloy formal/alloy/ChainNoExpect.als
if grep -q '^PASS ' "${work}/out"; then
  fail 'a broken input was accepted'
fi

expect_row() {
  if ! grep -Eq "^$1 +$2 +$3 +[0-9]+s$" "${work}/out"; then
    fail "expected $1 for $2 $3"
  fi
}

run_manifest 'false passes are closed: each of these must be FAIL or ERROR, never PASS' 'tla formal/tla/Term.tla violation formal/tla/TermDeadlock.cfg
tla formal/tla/Term.tla pass formal/tla/TermDeadlock.cfg
tla formal/tla/Term.tla violation formal/tla/TermUnreachable.cfg
tla formal/tla/AssumeFalse.tla violation
tla formal/tla/AssumeFalse.tla pass
tla formal/tla/AssumeEval.tla violation
tla formal/tla/AssumeEval.tla pass
tla formal/tla/Term.tla violation formal/tla/TermActionEval.cfg
tla formal/tla/Term.tla violation formal/tla/TermInvariantEval.cfg
alloy formal/alloy/ChainWrongCheck.als pass
alloy formal/alloy/ChainWrongCheck.als violation
alloy formal/alloy/ChainWrongRun.als pass
alloy formal/alloy/ChainWrongRun.als violation
alloy formal/alloy/ChainHigherOrder.als pass
alloy formal/alloy/ChainHigherOrder.als violation
lean formal/lean/proof-axiom-unaudited pass
lean formal/lean/proof-unsafe pass
lean formal/lean/proof-error pass
lean formal/lean/proof-syntax pass
lean formal/lean/proof-syntax violation
lean formal/lean/proof-unknown violation
lean formal/lean/proof-comment violation
lean formal/lean/proof-lint pass
lean formal/lean/proof-lint violation
alloy formal/alloy/ChainCommentTrick.als pass
alloy formal/alloy/ChainCommentTrick.als violation
lean formal/lean/proof-split-native pass
lean formal/lean/proof-unaudited pass
lean formal/lean/proof-unaudited violation
lean formal/lean/proof-unknown-quoted pass
lean formal/lean/proof-unknown-quoted violation
lean formal/lean/proof-unbuilt pass
lean formal/lean/proof-unbuilt violation
alloy formal/alloy/ChainQuotedExpect.als pass'
if [ "${rc}" -ne 1 ]; then
  fail "the false-pass manifest exited ${rc}, expected 1"
fi
if grep -q '^PASS ' "${work}/out"; then
  fail 'a false-pass case was accepted'
fi
expect_row FAIL tla 'formal/tla/Term.tla expect=violation config=formal/tla/TermDeadlock.cfg'
expect_row FAIL tla 'formal/tla/Term.tla expect=pass config=formal/tla/TermDeadlock.cfg'
expect_row FAIL tla 'formal/tla/Term.tla expect=violation config=formal/tla/TermUnreachable.cfg'
expect_row FAIL tla 'formal/tla/AssumeFalse.tla expect=violation'
expect_row FAIL tla 'formal/tla/AssumeFalse.tla expect=pass'
expect_row ERROR tla 'formal/tla/AssumeEval.tla expect=violation'
expect_row ERROR tla 'formal/tla/AssumeEval.tla expect=pass'
expect_row ERROR tla 'formal/tla/Term.tla expect=violation config=formal/tla/TermActionEval.cfg'
expect_row ERROR tla 'formal/tla/Term.tla expect=violation config=formal/tla/TermInvariantEval.cfg'
expect_row FAIL alloy 'formal/alloy/ChainWrongCheck.als expect=pass'
expect_row FAIL alloy 'formal/alloy/ChainWrongCheck.als expect=violation'
expect_row FAIL alloy 'formal/alloy/ChainWrongRun.als expect=pass'
expect_row FAIL alloy 'formal/alloy/ChainWrongRun.als expect=violation'
expect_row ERROR alloy 'formal/alloy/ChainHigherOrder.als expect=pass'
expect_row ERROR alloy 'formal/alloy/ChainHigherOrder.als expect=violation'
expect_row FAIL lean 'formal/lean/proof-axiom-unaudited expect=pass'
expect_row FAIL lean 'formal/lean/proof-unsafe expect=pass'
expect_row FAIL lean 'formal/lean/proof-error expect=pass'
expect_row ERROR lean 'formal/lean/proof-syntax expect=pass'
expect_row ERROR lean 'formal/lean/proof-syntax expect=violation'
expect_row ERROR lean 'formal/lean/proof-unknown expect=violation'
expect_row ERROR lean 'formal/lean/proof-comment expect=violation'
expect_row FAIL lean 'formal/lean/proof-lint expect=pass'
expect_row FAIL lean 'formal/lean/proof-lint expect=violation'
expect_row FAIL alloy 'formal/alloy/ChainCommentTrick.als expect=pass'
expect_row FAIL alloy 'formal/alloy/ChainCommentTrick.als expect=violation'
expect_row FAIL lean 'formal/lean/proof-split-native expect=pass'
expect_row FAIL lean 'formal/lean/proof-unaudited expect=pass'
expect_row FAIL lean 'formal/lean/proof-unaudited expect=violation'
expect_row ERROR lean 'formal/lean/proof-unknown-quoted expect=pass'
expect_row ERROR lean 'formal/lean/proof-unknown-quoted expect=violation'
expect_row ERROR lean 'formal/lean/proof-unbuilt expect=pass'
expect_row ERROR lean 'formal/lean/proof-unbuilt expect=violation'
expect_row FAIL alloy 'formal/alloy/ChainQuotedExpect.als expect=pass'
if ! grep -q 'CHECK_DEADLOCK FALSE' "${work}/out"; then
  fail 'the deadlock failure did not explain CHECK_DEADLOCK FALSE'
fi
if ! grep -q 'check must expect 0' "${work}/out" || ! grep -q 'run must expect 1' "${work}/out"; then
  fail 'the Alloy expect pairing failure did not name the rule'
fi
if ! grep -q 'run must expect 1, not 0: run impossible for 3 expect 0' "${work}/out"; then
  fail 'the commented-around Alloy run was not named'
fi
if ! grep -q 'formal/lean/proof-split-native/ProofSplitNative.lean:4: decide +native' "${work}/out"; then
  fail 'the split decide +native was not reported at the line of decide'
fi
if ! grep -q 'theorem unchecked' "${work}/out"; then
  fail 'the unaudited Lean theorem was not named'
fi

run_manifest 'comments are ignored and hidden bypass constructs are still violations' 'alloy formal/alloy/ChainComments.als pass
alloy formal/alloy/ChainStrings.als pass
lean formal/lean/proof-split-native violation'
if [ "${rc}" -ne 0 ]; then
  fail "the comment and split-token manifest exited ${rc}, expected 0"
fi
expect_row PASS alloy 'formal/alloy/ChainComments.als expect=pass'
expect_row PASS alloy 'formal/alloy/ChainStrings.als expect=pass'
expect_row PASS lean 'formal/lean/proof-split-native expect=violation'

tla_version=$(sed -n 's/^tla_version=//p' "${runner}")
tla_pin=$(sed -n 's/^tla_sha256=//p' "${runner}")
tampered_tools="${work}/tampered-tools"
mkdir -p "${tampered_tools}"
printf 'tampered\n' >"${tampered_tools}/tla2tools-${tla_version}.jar"
printf '\n=== a tampered cached jar is replaced by a verified download ===\n'
printf 'tla formal/tla/Lock.tla pass\n' >"${project}/formal/checks"
rc=0
(cd "${project}" && FORMAL_TOOLS_DIR="${tampered_tools}" "${runner_shell}" formal/verify.sh) >"${work}/out" 2>&1 || rc=$?
cat "${work}/out"
if [ "${rc}" -ne 0 ]; then
  fail "the run with a tampered cached jar exited ${rc}, expected 0"
fi
if command -v sha256sum >/dev/null 2>&1; then
  tampered_actual=$(sha256sum "${tampered_tools}/tla2tools-${tla_version}.jar" | cut -d ' ' -f 1)
else
  tampered_actual=$(shasum -a 256 "${tampered_tools}/tla2tools-${tla_version}.jar" | cut -d ' ' -f 1)
fi
if [ "${tampered_actual}" != "${tla_pin}" ]; then
  fail 'the tampered jar was not replaced by one matching the pinned SHA-256'
fi

printf '%s\n' "${pass_manifest}" >"${project}/formal/checks"
printf '\n=== a name filter runs only the matching checks ===\n'
(cd "${project}" && "${runner_shell}" formal/verify.sh ChainBug) >"${work}/out" 2>&1 || fail 'the ChainBug filter run failed'
cat "${work}/out"
if [ "$(grep -c '^PASS ' "${work}/out")" -ne 1 ]; then
  fail 'the filter should select exactly one check'
fi

if [ "${failed}" -ne 0 ]; then
  exit 1
fi

printf '\nToolchain checks passed: real TLC, Alloy, and Lean agree with every expectation, and every flipped expectation fails.\n'
