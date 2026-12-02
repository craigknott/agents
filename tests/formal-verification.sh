#!/bin/sh

set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
repo_root=$(CDPATH= cd -- "${script_dir}/.." && pwd -P)
assets_dir="${repo_root}/skills/formal-verification/assets"
runner=${FORMAL_RUNNER:-"${assets_dir}/verify.sh"}
fixtures="${script_dir}/fixtures/formal"
stub_bin="${fixtures}/stubs"
captured="${fixtures}/captured"

runner_shell=$(command -v "${FORMAL_TEST_SHELL:-sh}")

work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT HUP INT TERM

tla_version=$(sed -n 's/^tla_version=//p' "${runner}")
alloy_version=$(sed -n 's/^alloy_version=//p' "${runner}")
tla_jar_name="tla2tools-${tla_version}.jar"
alloy_jar_name="alloy-${alloy_version}.jar"
stub_jar_body=stub-jar
if command -v sha256sum >/dev/null 2>&1; then
  stub_jar_digest=$(printf '%s\n' "${stub_jar_body}" | sha256sum | cut -d ' ' -f 1)
else
  stub_jar_digest=$(printf '%s\n' "${stub_jar_body}" | shasum -a 256 | cut -d ' ' -f 1)
fi

limited_bin="${work}/limited-bin"
mkdir -p "${limited_bin}"
for utility in sh sed awk grep tr mktemp date cat mkdir rm mv head tail sort wc dirname basename cut shasum sha256sum chmod uname ls id find; do
  utility_path=$(command -v "${utility}" 2>/dev/null || true)
  if [ -x "${utility_path}" ] && [ -f "${utility_path}" ]; then
    ln -s "${utility_path}" "${limited_bin}/${utility}"
  fi
done

full_path="${stub_bin}:${PATH}"
limited_path="${limited_bin}"
limited_with_stubs="${stub_bin}:${limited_bin}"
no_java_stubs="${work}/no-java-stubs"
mkdir -p "${no_java_stubs}"
ln -s "${stub_bin}/lake" "${no_java_stubs}/lake"
ln -s "${stub_bin}/curl" "${no_java_stubs}/curl"
no_java_path="${no_java_stubs}:${limited_bin}"

failed=0
case_number=0

fail() {
  printf 'FAIL [%s]: %s\n' "${case_name}" "$*" >&2
  failed=1
}

new_case() {
  case_number=$((case_number + 1))
  case_name=$1
  project="${work}/project-${case_number}"
  tools_dir="${work}/tools-${case_number}"
  log="${work}/log-${case_number}"
  out="${work}/out-${case_number}"
  mkdir -p "${project}/formal" "${tools_dir}"
  : >"${log}"
  sed "s/^tla_sha256=.*/tla_sha256=${stub_jar_digest}/; s/^alloy_sha256=.*/alloy_sha256=${stub_jar_digest}/" \
    "${runner}" >"${project}/formal/verify.sh"
  cp -R "${fixtures}/tla" "${fixtures}/alloy" "${fixtures}/lean" "${project}/formal/"
  extra_env=
  run_path=${full_path}
}

seed_jars() {
  printf '%s\n' "${stub_jar_body}" >"${tools_dir}/${tla_jar_name}"
  printf '%s\n' "${stub_jar_body}" >"${tools_dir}/${alloy_jar_name}"
}

manifest() {
  printf '%s\n' "$@" >"${project}/formal/checks"
}

run_runner() {
  rc=0
  (
    cd "${project}"
    env PATH="${run_path}" HOME="${work}/home" ELAN_HOME= FORMAL_TOOLS_DIR="${tools_dir}" \
      STUB_CAPTURED="${captured}" STUB_LOG="${log}" ${extra_env} \
      "${runner_shell}" formal/verify.sh "$@"
  ) >"${out}" 2>&1 </dev/null || rc=$?
}

expect_rc() {
  if [ "${rc}" -ne "$1" ]; then
    fail "exit status ${rc}, expected $1"
    sed 's/^/    out| /' "${out}" >&2
  fi
}

expect_out() {
  if ! grep -Eq -- "$1" "${out}"; then
    fail "output does not match: $1"
    sed 's/^/    out| /' "${out}" >&2
  fi
}

expect_text() {
  if ! grep -Fq -- "$1" "${out}"; then
    fail "output lacks: $1"
    sed 's/^/    out| /' "${out}" >&2
  fi
}

expect_no_out() {
  if grep -Eq -- "$1" "${out}"; then
    fail "output unexpectedly matches: $1"
    sed 's/^/    out| /' "${out}" >&2
  fi
}

expect_log() {
  if ! grep -Fq -- "$1" "${log}"; then
    fail "tool log lacks: $1"
    sed 's/^/    log| /' "${log}" >&2
  fi
}

expect_no_log() {
  if grep -Fq -- "$1" "${log}"; then
    fail "tool log unexpectedly has: $1"
    sed 's/^/    log| /' "${log}" >&2
  fi
}

status_line() {
  printf '^%s +%s +%s +expect=%s( +config=[^ ]+)? +[0-9]+s$' "$1" "$2" "$3" "$4"
}

synthetic() {
  base="${work}/synthetic-$1"
  printf '%s\n' "$2" >"${base}.out"
  printf '%s\n' "$3" >"${base}.exit"
}

lean_log_with() {
  synthetic "$1" "$(cat "${captured}/lake-pass.out")
$2" 0
}

new_case 'manifest missing'
run_runner
expect_rc 2
expect_out 'formal/checks'

new_case 'manifest empty'
: >"${project}/formal/checks"
run_runner
expect_rc 2
expect_out 'no checks'

new_case 'manifest unknown tool'
manifest 'prolog formal/tla/Lock.tla pass'
run_runner
expect_rc 2
expect_out 'checks:1: unknown tool'

new_case 'manifest bad expectation'
manifest 'tla formal/tla/Lock.tla maybe'
run_runner
expect_rc 2
expect_out 'checks:1: expect must be pass or violation'

new_case 'manifest too few fields'
manifest 'tla formal/tla/Lock.tla'
run_runner
expect_rc 2
expect_out 'checks:1: expected'

new_case 'manifest too many fields'
manifest 'tla formal/tla/Lock.tla pass formal/tla/Lock.cfg extra'
run_runner
expect_rc 2
expect_out 'checks:1: expected'

new_case 'manifest missing spec file'
manifest 'tla formal/tla/Nope.tla pass'
run_runner
expect_rc 2
expect_out 'checks:1: file not found: formal/tla/Nope.tla'

new_case 'manifest missing default config'
cp "${project}/formal/tla/Lock.tla" "${project}/formal/tla/NoConfig.tla"
manifest 'tla formal/tla/NoConfig.tla pass'
run_runner
expect_rc 2
expect_out 'checks:1: file not found: formal/tla/NoConfig.cfg'

new_case 'manifest tla path without the .tla suffix'
manifest 'tla formal/tla/Lock.cfg pass'
run_runner
expect_rc 2
expect_out 'checks:1: tla path must end in .tla'

new_case 'manifest missing explicit config'
manifest 'tla formal/tla/Lock.tla pass formal/tla/Nope.cfg'
run_runner
expect_rc 2
expect_out 'checks:1: config not found: formal/tla/Nope.cfg'

new_case 'manifest config on a non-tla check'
manifest 'alloy formal/alloy/Chain.als pass formal/tla/Lock.cfg'
run_runner
expect_rc 2
expect_out 'checks:1: only tla checks take a config'

new_case 'manifest lean path without a Lake project'
manifest 'lean formal/tla pass'
run_runner
expect_rc 2
expect_out 'checks:1: not a Lake project'

new_case 'manifest reports every error before running anything'
manifest 'prolog a pass' 'tla formal/tla/Lock.tla maybe'
run_runner
expect_rc 2
expect_out 'checks:1: unknown tool'
expect_out 'checks:2: expect must be pass or violation'
expect_no_log 'java'

new_case 'filter matching nothing'
manifest 'tla formal/tla/Lock.tla pass'
run_runner NoSuchCheck
expect_rc 2
expect_out 'no checks match'

new_case 'too many arguments'
manifest 'tla formal/tla/Lock.tla pass'
run_runner one two
expect_rc 2
expect_out 'usage'

new_case 'checks.example lines are well formed'
example_errors=$(awk '
  NF == 0 { next }
  NF < 3 || NF > 4 { print NR ": field count"; next }
  $1 != "tla" && $1 != "alloy" && $1 != "lean" { print NR ": tool"; next }
  $3 != "pass" && $3 != "violation" { print NR ": expect"; next }
  NF == 4 && $1 != "tla" { print NR ": config" }
' "${assets_dir}/checks.example")
if [ -n "${example_errors}" ]; then
  fail "checks.example: ${example_errors}"
fi
if ! grep -q '^tla ' "${assets_dir}/checks.example" ||
  ! grep -q '^alloy ' "${assets_dir}/checks.example" ||
  ! grep -q '^lean ' "${assets_dir}/checks.example"; then
  fail 'checks.example should show all three tools'
fi

new_case 'tla pass'
seed_jars
manifest 'tla formal/tla/Lock.tla pass'
extra_env='STUB_SANY=sany-ok STUB_TLC=tlc-pass'
run_runner
expect_rc 0
expect_out "$(status_line PASS tla formal/tla/Lock.tla pass)"
expect_out '1 passed, 0 failed, 0 errors'
expect_log 'tla2sany.SANY formal/tla/Lock.tla'
expect_log 'tlc2.TLC'
expect_log '-workers auto'
expect_log '-cleanup'
expect_log '-metadir'
expect_log '-config formal/tla/Lock.cfg'
expect_log "${tla_jar_name}"
expect_no_log 'curl'

new_case 'tla explicit config'
seed_jars
manifest 'tla formal/tla/Lock.tla violation formal/tla/LockWitness.cfg'
extra_env='STUB_SANY=sany-ok STUB_TLC=tlc-witness'
run_runner
expect_rc 0
expect_out "$(status_line PASS tla formal/tla/Lock.tla violation)"
expect_log '-config formal/tla/LockWitness.cfg'
expect_out 'expect=violation config=formal/tla/LockWitness.cfg [0-9]+s$'

new_case 'tla expected violation'
seed_jars
manifest 'tla formal/tla/LockBug.tla violation'
extra_env='STUB_SANY=sany-ok STUB_TLC=tlc-invariant'
run_runner
expect_rc 0
expect_out "$(status_line PASS tla formal/tla/LockBug.tla violation)"

new_case 'tla unexpected violation fails and shows the counterexample'
seed_jars
manifest 'tla formal/tla/LockBug.tla pass'
extra_env='STUB_SANY=sany-ok STUB_TLC=tlc-invariant'
run_runner
expect_rc 1
expect_out "$(status_line FAIL tla formal/tla/LockBug.tla pass)"
expect_out 'Invariant MutualExclusion is violated'
expect_out 'State 1: <Initial predicate>'
expect_out '0 passed, 1 failed, 0 errors'

new_case 'tla expected violation but model passes'
seed_jars
manifest 'tla formal/tla/Lock.tla violation'
extra_env='STUB_SANY=sany-ok STUB_TLC=tlc-pass'
run_runner
expect_rc 1
expect_out "$(status_line FAIL tla formal/tla/Lock.tla violation)"

for capture in tlc-invariant tlc-liveness tlc-assert tlc-witness tlc-term-initial tlc-term-action tlc-term-witness; do
  new_case "tla real violation from ${capture} is an expected violation"
  seed_jars
  manifest 'tla formal/tla/Lock.tla violation'
  extra_env="STUB_SANY=sany-ok STUB_TLC=${capture}"
  run_runner
  expect_rc 0
  expect_out "$(status_line PASS tla formal/tla/Lock.tla violation)"
done

for capture in tlc-assume tlc-assume-false; do
  new_case "tla assumption failure from ${capture} on a violation row fails"
  seed_jars
  manifest 'tla formal/tla/Lock.tla violation'
  extra_env="STUB_SANY=sany-ok STUB_TLC=${capture}"
  run_runner
  expect_rc 1
  expect_out "$(status_line FAIL tla formal/tla/Lock.tla violation)"
  expect_out 'assumption failure is not the expected property violation'
  expect_no_out '^PASS'
done

for capture in tlc-deadlock tlc-term-deadlock; do
  new_case "tla deadlock from ${capture} on a violation row fails and says how to allow termination"
  seed_jars
  manifest 'tla formal/tla/Lock.tla violation'
  extra_env="STUB_SANY=sany-ok STUB_TLC=${capture}"
  run_runner
  expect_rc 1
  expect_out "$(status_line FAIL tla formal/tla/Lock.tla violation)"
  expect_out 'deadlock is not the expected property violation'
  expect_out 'CHECK_DEADLOCK FALSE'
  expect_no_out '^PASS'
done

new_case 'tla deadlocking witness with a reachable-goal config is an expected violation'
seed_jars
manifest 'tla formal/tla/Term.tla violation formal/tla/TermWitness.cfg'
extra_env='STUB_SANY=sany-ok STUB_TLC=tlc-term-witness'
run_runner
expect_rc 0
expect_out "$(status_line PASS tla formal/tla/Term.tla violation)"

new_case 'tla witness whose goal is unreachable fails even when deadlock checking is off'
seed_jars
manifest 'tla formal/tla/Term.tla violation formal/tla/TermUnreachable.cfg'
extra_env='STUB_SANY=sany-ok STUB_TLC=tlc-term-unreachable'
run_runner
expect_rc 1
expect_out "$(status_line FAIL tla formal/tla/Term.tla violation)"
expect_out 'no violation'

for capture in tlc-assume tlc-assume-false; do
  new_case "tla assumption failure from ${capture} on a pass row fails"
  seed_jars
  manifest 'tla formal/tla/Lock.tla pass'
  extra_env="STUB_SANY=sany-ok STUB_TLC=${capture}"
  run_runner
  expect_rc 1
  expect_out "$(status_line FAIL tla formal/tla/Lock.tla pass)"
  expect_out 'Assumption'
done

new_case 'tla deadlock on a pass row fails and says how to allow termination'
seed_jars
manifest 'tla formal/tla/Lock.tla pass'
extra_env='STUB_SANY=sany-ok STUB_TLC=tlc-term-deadlock'
run_runner
expect_rc 1
expect_out "$(status_line FAIL tla formal/tla/Lock.tla pass)"
expect_out 'Deadlock reached'
expect_out 'CHECK_DEADLOCK FALSE'

for exit_code in 12 13; do
  synthetic "action-eval-${exit_code}" "$(cat "${captured}/tlc-term-action-eval.out")" "${exit_code}"
  for row_expect in violation pass; do
    new_case "tla action-property evaluation error with exit ${exit_code} is an error on a ${row_expect} row"
    seed_jars
    manifest "tla formal/tla/Lock.tla ${row_expect}"
    extra_env="STUB_SANY=sany-ok STUB_TLC=${work}/synthetic-action-eval-${exit_code}"
    run_runner
    expect_rc 1
    expect_out "$(status_line ERROR tla formal/tla/Lock.tla "${row_expect}")"
    expect_out 'Evaluating action property DivAction failed'
    expect_no_out '^PASS'
  done
done

synthetic invariant-eval-12 "$(cat "${captured}/tlc-term-invariant-eval.out")" 12
new_case 'tla invariant evaluation error with exit 12 is an error on a violation row'
seed_jars
manifest 'tla formal/tla/Lock.tla violation'
extra_env="STUB_SANY=sany-ok STUB_TLC=${work}/synthetic-invariant-eval-12"
run_runner
expect_rc 1
expect_out "$(status_line ERROR tla formal/tla/Lock.tla violation)"
expect_no_out '^PASS'

synthetic violation-then-eval "$(cat "${captured}/tlc-invariant.out")
Error: The second argument of \\div is 0." 12
new_case 'tla real violation followed by an evaluation error is an error'
seed_jars
manifest 'tla formal/tla/Lock.tla violation'
extra_env="STUB_SANY=sany-ok STUB_TLC=${work}/synthetic-violation-then-eval"
run_runner
expect_rc 1
expect_out "$(status_line ERROR tla formal/tla/Lock.tla violation)"
expect_no_out '^PASS'

for capture in tlc-assume-eval tlc-term-action-eval; do
  for row_expect in violation pass; do
    new_case "tla ${capture} is an error on a ${row_expect} row"
    seed_jars
    manifest "tla formal/tla/Lock.tla ${row_expect}"
    extra_env="STUB_SANY=sany-ok STUB_TLC=${capture}"
    run_runner
    expect_rc 1
    expect_out "$(status_line ERROR tla formal/tla/Lock.tla "${row_expect}")"
    expect_no_out '^PASS'
  done
done

synthetic bare-12 'Error: something unrecognised happened' 12
new_case 'tla exit 12 without a recognised violation message is an error'
seed_jars
manifest 'tla formal/tla/Lock.tla violation'
extra_env="STUB_SANY=sany-ok STUB_TLC=${work}/synthetic-bare-12"
run_runner
expect_rc 1
expect_out "$(status_line ERROR tla formal/tla/Lock.tla violation)"
expect_no_out '^PASS'

synthetic empty-12 '' 12
new_case 'tla exit 12 with no output at all is an error'
seed_jars
manifest 'tla formal/tla/Lock.tla violation'
extra_env="STUB_SANY=sany-ok STUB_TLC=${work}/synthetic-empty-12"
run_runner
expect_rc 1
expect_out "$(status_line ERROR tla formal/tla/Lock.tla violation)"

synthetic assert-as-12 "$(cat "${captured}/tlc-assert.out")" 12
new_case 'tla violation message that does not match the exit code is an error'
seed_jars
manifest 'tla formal/tla/Lock.tla violation'
extra_env="STUB_SANY=sany-ok STUB_TLC=${work}/synthetic-assert-as-12"
run_runner
expect_rc 1
expect_out "$(status_line ERROR tla formal/tla/Lock.tla violation)"
expect_no_out '^PASS'

for capture in tlc-parse tlc-eval tlc-config; do
  new_case "tla ${capture} is an error, never an expected violation"
  seed_jars
  manifest 'tla formal/tla/Lock.tla violation'
  extra_env="STUB_SANY=sany-ok STUB_TLC=${capture}"
  run_runner
  expect_rc 1
  expect_out "$(status_line ERROR tla formal/tla/Lock.tla violation)"
  expect_no_out '^PASS'
done

new_case 'tla parse error caught by SANY is an error under expect violation'
seed_jars
manifest 'tla formal/tla/Broken.tla violation'
extra_env='STUB_SANY=sany-error STUB_TLC=tlc-invariant'
run_runner
expect_rc 1
expect_out "$(status_line ERROR tla formal/tla/Broken.tla violation)"
expect_out 'Parse Error'
expect_no_log 'tlc2.TLC'

new_case 'tla semantic error reported by SANY with exit 0 is still an error'
seed_jars
manifest 'tla formal/tla/Lock.tla pass'
extra_env='STUB_SANY=sany-semantic STUB_TLC=tlc-pass'
run_runner
expect_rc 1
expect_out "$(status_line ERROR tla formal/tla/Lock.tla pass)"
expect_out 'Unknown operator'
expect_no_log 'tlc2.TLC'

new_case 'tla pass expectation with a parse failure is an error'
seed_jars
manifest 'tla formal/tla/Broken.tla pass'
extra_env='STUB_SANY=sany-ok STUB_TLC=tlc-parse'
run_runner
expect_rc 1
expect_out "$(status_line ERROR tla formal/tla/Broken.tla pass)"

new_case 'filter selects checks by path'
seed_jars
manifest 'tla formal/tla/Lock.tla pass' 'tla formal/tla/LockBug.tla violation'
extra_env='STUB_SANY=sany-ok STUB_TLC=tlc-invariant'
run_runner LockBug
expect_rc 0
expect_out "$(status_line PASS tla formal/tla/LockBug.tla violation)"
expect_no_out 'formal/tla/Lock.tla'
expect_out '1 passed, 0 failed, 0 errors'

new_case 'alloy command without expect fails before running the tool'
seed_jars
manifest 'alloy formal/alloy/ChainNoExpect.als pass'
extra_env='STUB_ALLOY=alloy-pass'
run_runner
expect_rc 1
expect_out "$(status_line FAIL alloy formal/alloy/ChainNoExpect.als pass)"
expect_out 'check NoSelfLoop for 5'
expect_out 'without expect'
expect_no_log ' exec '

new_case 'alloy command without expect fails under expect violation too'
seed_jars
manifest 'alloy formal/alloy/ChainNoExpect.als violation'
extra_env='STUB_ALLOY=alloy-check-sat'
run_runner
expect_rc 1
expect_out "$(status_line FAIL alloy formal/alloy/ChainNoExpect.als violation)"
expect_no_log ' exec '

new_case 'alloy pass'
seed_jars
manifest 'alloy formal/alloy/Chain.als pass'
extra_env='STUB_ALLOY=alloy-pass'
run_runner
expect_rc 0
expect_out "$(status_line PASS alloy formal/alloy/Chain.als pass)"
expect_log ' exec '
expect_log 'formal/alloy/Chain.als'
expect_log "-jar ${tools_dir}/${alloy_jar_name}"

new_case 'alloy temporal model pass'
seed_jars
manifest 'alloy formal/alloy/Door.als pass'
extra_env='STUB_ALLOY=alloy-temporal'
run_runner
expect_rc 0
expect_out "$(status_line PASS alloy formal/alloy/Door.als pass)"

new_case 'alloy counterexample under expect 0 fails'
seed_jars
manifest 'alloy formal/alloy/ChainBug.als pass'
extra_env='STUB_ALLOY=alloy-check-sat'
run_runner
expect_rc 1
expect_out "$(status_line FAIL alloy formal/alloy/ChainBug.als pass)"
expect_out 'satisfied against expectation'
expect_out 'NoSelfLoop'

new_case 'alloy counterexample under expect 0 is an expected violation'
seed_jars
manifest 'alloy formal/alloy/ChainBug.als violation'
extra_env='STUB_ALLOY=alloy-check-sat'
run_runner
expect_rc 0
expect_out "$(status_line PASS alloy formal/alloy/ChainBug.als violation)"

new_case 'alloy unsatisfiable run under expect 1 fails'
seed_jars
manifest 'alloy formal/alloy/ChainVacuous.als pass'
extra_env='STUB_ALLOY=alloy-run-unsat'
run_runner
expect_rc 1
expect_out "$(status_line FAIL alloy formal/alloy/ChainVacuous.als pass)"
expect_out 'not satisfied against expectation'
expect_out 'hasLink'

new_case 'alloy unsatisfiable run under expect 1 is an expected violation'
seed_jars
manifest 'alloy formal/alloy/ChainVacuous.als violation'
extra_env='STUB_ALLOY=alloy-run-unsat'
run_runner
expect_rc 0
expect_out "$(status_line PASS alloy formal/alloy/ChainVacuous.als violation)"

new_case 'alloy expected violation but every command is met'
seed_jars
manifest 'alloy formal/alloy/Chain.als violation'
extra_env='STUB_ALLOY=alloy-pass'
run_runner
expect_rc 1
expect_out "$(status_line FAIL alloy formal/alloy/Chain.als violation)"

new_case 'alloy syntax error is an error, never an expected violation'
seed_jars
manifest 'alloy formal/alloy/Broken.als violation'
extra_env='STUB_ALLOY=alloy-syntax'
run_runner
expect_rc 1
expect_out "$(status_line ERROR alloy formal/alloy/Broken.als violation)"
expect_out 'Syntax error'
expect_no_out 'excuting sub command'
expect_no_out '^[[:space:]]+at '

new_case 'alloy result count differing from the commands in the file is an error'
seed_jars
synthetic one-line '00. check NoSelfLoop               0       UNSAT' 0
manifest 'alloy formal/alloy/Chain.als pass'
extra_env="STUB_ALLOY=${work}/synthetic-one-line"
run_runner
expect_rc 1
expect_out "$(status_line ERROR alloy formal/alloy/Chain.als pass)"

new_case 'alloy exit status 0 with a contradicting result is an error'
seed_jars
synthetic exit0-contradiction '00. check NoSelfLoop               0    1/1     SAT expects=0
01. run   hasLink                  0    1/1     SAT' 0
manifest 'alloy formal/alloy/Chain.als pass'
extra_env="STUB_ALLOY=${work}/synthetic-exit0-contradiction"
run_runner
expect_rc 1
expect_out "$(status_line ERROR alloy formal/alloy/Chain.als pass)"

new_case 'alloy exit status 1 with a clean result is an error'
seed_jars
synthetic exit1-clean '00. check NoSelfLoop               0       UNSAT
01. run   hasLink                  0    1/1     SAT' 1
manifest 'alloy formal/alloy/Chain.als pass'
extra_env="STUB_ALLOY=${work}/synthetic-exit1-clean"
run_runner
expect_rc 1
expect_out "$(status_line ERROR alloy formal/alloy/Chain.als pass)"

for row_expect in pass violation; do
  new_case "alloy check with expect 1 fails on a ${row_expect} row and names the command"
  seed_jars
  manifest "alloy formal/alloy/ChainWrongCheck.als ${row_expect}"
  extra_env='STUB_ALLOY=alloy-wrong-check'
  run_runner
  expect_rc 1
  expect_out "$(status_line FAIL alloy formal/alloy/ChainWrongCheck.als "${row_expect}")"
  expect_out 'check NoSelfLoop for 5 expect 1'
  expect_out 'check must expect 0'
  expect_no_log ' exec '
  expect_no_out '^PASS'

  new_case "alloy run with expect 0 fails on a ${row_expect} row and names the command"
  seed_jars
  manifest "alloy formal/alloy/ChainWrongRun.als ${row_expect}"
  extra_env='STUB_ALLOY=alloy-wrong-run'
  run_runner
  expect_rc 1
  expect_out "$(status_line FAIL alloy formal/alloy/ChainWrongRun.als "${row_expect}")"
  expect_out 'run hasLink for 3 expect 0'
  expect_out 'run must expect 1'
  expect_no_log ' exec '
  expect_no_out '^PASS'

  new_case "alloy solver exception is an error on a ${row_expect} row"
  seed_jars
  manifest "alloy formal/alloy/ChainHigherOrder.als ${row_expect}"
  extra_env='STUB_ALLOY=alloy-solver-error'
  run_runner
  expect_rc 1
  expect_out "$(status_line ERROR alloy formal/alloy/ChainHigherOrder.als "${row_expect}")"
  expect_out 'allSubsets'
  expect_out 'could not be solved|higher-order'
  expect_no_out '^PASS'
done

synthetic exception-ends-in-sat '00. check NoSelfLoop               0 !java.lang.IllegalStateException: solver gave up with SAT
01. run   hasLink                  0    1/1     SAT' 1
synthetic exception-plain '00. check NoSelfLoop               0       UNSAT
01. run   hasLink                  0 !java.lang.IllegalStateException: solver gave up' 1
synthetic exception-with-errors '00. check NoSelfLoop               0 !java.lang.IllegalStateException: solver gave up with SAT
01. run   hasLink                  0    1/1     SAT
Errors
  0. [TranslateAlloyToKodkod.execute_commandFromBook] command NoSelfLoop could not be solved: solver gave up with SAT' 1
for exception_case in exception-ends-in-sat exception-plain exception-with-errors; do
  for row_expect in pass violation; do
    new_case "alloy ${exception_case} output is an error on a ${row_expect} row"
    seed_jars
    manifest "alloy formal/alloy/Chain.als ${row_expect}"
    extra_env="STUB_ALLOY=${work}/synthetic-${exception_case}"
    run_runner
    expect_rc 1
    expect_out "$(status_line ERROR alloy formal/alloy/Chain.als "${row_expect}")"
    expect_no_out '^PASS'
  done
done

synthetic receipt-error "$(cat "${captured}/alloy-check-sat.out")
  2. failed to save receipt: disk full" 1
new_case 'alloy receipt failure alongside a contradicted command is an error under expect violation'
seed_jars
manifest 'alloy formal/alloy/ChainBug.als violation'
extra_env="STUB_ALLOY=${work}/synthetic-receipt-error"
run_runner
expect_rc 1
expect_out "$(status_line ERROR alloy formal/alloy/ChainBug.als violation)"
expect_out 'failed to save receipt'
expect_no_out '^PASS'

synthetic thread-exception "00. check NoSelfLoop               0    1/1     SAT expects=0
01. run   hasLink                  0    1/1     SAT
Exception in thread \"main\" java.lang.OutOfMemoryError: Java heap space" 1
new_case 'alloy uncaught exception alongside a contradicted command is an error under expect violation'
seed_jars
manifest 'alloy formal/alloy/ChainBug.als violation'
extra_env="STUB_ALLOY=${work}/synthetic-thread-exception"
run_runner
expect_rc 1
expect_out "$(status_line ERROR alloy formal/alloy/ChainBug.als violation)"
expect_no_out '^PASS'

for row_expect in pass violation; do
  new_case "alloy stale check in a block comment and a run behind an inline comment fail on a ${row_expect} row"
  seed_jars
  manifest "alloy formal/alloy/ChainCommentTrick.als ${row_expect}"
  extra_env='STUB_ALLOY=alloy-comment-trick'
  run_runner
  expect_rc 1
  expect_out "$(status_line FAIL alloy formal/alloy/ChainCommentTrick.als "${row_expect}")"
  expect_out 'run must expect 1, not 0: run impossible for 3 expect 0'
  expect_no_log ' exec '
  expect_no_out '^PASS'
done

new_case 'alloy commands inside comments are ignored and commands behind comments are found'
seed_jars
manifest 'alloy formal/alloy/ChainComments.als pass'
extra_env='STUB_ALLOY=alloy-comments'
run_runner
expect_rc 0
expect_out "$(status_line PASS alloy formal/alloy/ChainComments.als pass)"
expect_log ' exec '

new_case 'alloy two commands on one line behind other declarations are both found'
seed_jars
printf '%s\n' 'sig Node { next: lone Node } pred hasLink { some n: Node | some n.next } assert NoSelfLoop { no n: Node | n.next = n } check NoSelfLoop for 5 expect 0 run hasLink for 3 expect 1' >"${project}/formal/alloy/Inline.als"
manifest 'alloy formal/alloy/Inline.als pass'
extra_env='STUB_ALLOY=alloy-pass'
run_runner
expect_rc 0
expect_out "$(status_line PASS alloy formal/alloy/Inline.als pass)"

new_case 'alloy two inline commands whose expectations are wrong are both reported'
seed_jars
printf '%s\n' 'sig Node { next: lone Node } pred hasLink { some n: Node | some n.next } assert NoSelfLoop { no n: Node | n.next = n } check NoSelfLoop for 5 expect 1 run hasLink for 3 expect 0' >"${project}/formal/alloy/Inline.als"
manifest 'alloy formal/alloy/Inline.als pass'
extra_env='STUB_ALLOY=alloy-pass'
run_runner
expect_rc 1
expect_out "$(status_line FAIL alloy formal/alloy/Inline.als pass)"
expect_out 'check must expect 0, not 1: check NoSelfLoop for 5 expect 1'
expect_out 'run must expect 1, not 0: run hasLink for 3 expect 0'
expect_no_log ' exec '

for comment_marker in '//' '--' '/*'; do
  new_case "alloy expect that appears only in a ${comment_marker} comment does not count"
  seed_jars
  if [ "${comment_marker}" = '/*' ]; then
    printf '%s\n' 'sig Node { next: lone Node }' 'pred hasLink { some n: Node | some n.next }' 'assert NoSelfLoop { no n: Node | n.next = n }' 'check NoSelfLoop for 5 /* expect 0 */' 'run hasLink for 3 expect 1' >"${project}/formal/alloy/Hidden.als"
  else
    printf '%s\n' 'sig Node { next: lone Node }' 'pred hasLink { some n: Node | some n.next }' 'assert NoSelfLoop { no n: Node | n.next = n }' "check NoSelfLoop for 5 ${comment_marker} expect 0" 'run hasLink for 3 expect 1' >"${project}/formal/alloy/Hidden.als"
  fi
  manifest 'alloy formal/alloy/Hidden.als pass'
  extra_env='STUB_ALLOY=alloy-pass'
  run_runner
  expect_rc 1
  expect_out "$(status_line FAIL alloy formal/alloy/Hidden.als pass)"
  expect_out 'command without expect'
  expect_no_log ' exec '
done

new_case 'alloy command inside a multi-line block comment is not counted'
seed_jars
printf '%s\n' 'sig Node { next: lone Node }' 'pred hasLink { some n: Node | some n.next }' 'assert NoSelfLoop { no n: Node | n.next = n }' '/* old' 'run hasLink for 3 expect 1' '   check NoSelfLoop for 5 expect 0' '*/' 'check NoSelfLoop for 5 expect 0' >"${project}/formal/alloy/Stale.als"
manifest 'alloy formal/alloy/Stale.als pass'
extra_env='STUB_ALLOY=alloy-pass'
run_runner
expect_rc 1
expect_out "$(status_line ERROR alloy formal/alloy/Stale.als pass)"
expect_out 'reported 2 results for 1 commands'
expect_no_out '^PASS'

synthetic kinds-swapped '00. run   hasLink                  0       UNSAT
01. check NoSelfLoop               0    1/1     SAT' 0
for row_expect in pass violation; do
  new_case "alloy result kinds in a different order than the source commands are an error on a ${row_expect} row"
  seed_jars
  manifest "alloy formal/alloy/Chain.als ${row_expect}"
  extra_env="STUB_ALLOY=${work}/synthetic-kinds-swapped"
  run_runner
  expect_rc 1
  expect_out "$(status_line ERROR alloy formal/alloy/Chain.als "${row_expect}")"
  expect_out 'do not line up with the commands'
  expect_no_out '^PASS'
done

synthetic expects-mismatch '00. check NoSelfLoop               0    1/1     SAT expects=1
01. run   hasLink                  0    1/1     SAT
Error
  0. injected' 1
for row_expect in pass violation; do
  new_case "alloy expects value that disagrees with the source expectation is an error on a ${row_expect} row"
  seed_jars
  manifest "alloy formal/alloy/Chain.als ${row_expect}"
  extra_env="STUB_ALLOY=${work}/synthetic-expects-mismatch"
  run_runner
  expect_rc 1
  expect_out "$(status_line ERROR alloy formal/alloy/Chain.als "${row_expect}")"
  expect_out 'expects=1'
  expect_no_out '^PASS'
done

new_case 'lean pass'
manifest 'lean formal/lean/proof-ok pass'
extra_env='STUB_LAKE=lake-pass'
run_runner
expect_rc 0
expect_out "$(status_line PASS lean formal/lean/proof-ok pass)"
expect_log 'lake build --wfail'
expect_log "formal/lean/proof-ok)"

new_case 'lean sorry fails'
manifest 'lean formal/lean/proof-sorry pass'
extra_env='STUB_LAKE=lake-sorry'
run_runner
expect_rc 1
expect_out "$(status_line FAIL lean formal/lean/proof-sorry pass)"
expect_out 'declaration uses `sorry`'
expect_no_out '^trace:'

new_case 'lean sorry is an expected violation'
manifest 'lean formal/lean/proof-sorry violation'
extra_env='STUB_LAKE=lake-sorry'
run_runner
expect_rc 0
expect_out "$(status_line PASS lean formal/lean/proof-sorry violation)"

new_case 'lean extra axiom fails even though the build succeeds'
manifest 'lean formal/lean/proof-axiom pass'
extra_env='STUB_LAKE=lake-axiom'
run_runner
expect_rc 1
expect_out "$(status_line FAIL lean formal/lean/proof-axiom pass)"
expect_out 'sumTo_trusted'

new_case 'lean extra axiom is an expected violation'
manifest 'lean formal/lean/proof-axiom violation'
extra_env='STUB_LAKE=lake-axiom'
run_runner
expect_rc 0
expect_out "$(status_line PASS lean formal/lean/proof-axiom violation)"

new_case 'lean sorryAx in the log fails'
synthetic sorryax "info: ProofOk.lean:21:0: 'sumTo_formula' depends on axioms: [propext, sorryAx]
Build completed successfully (4 jobs)." 0
manifest 'lean formal/lean/proof-ok pass'
extra_env="STUB_LAKE=${work}/synthetic-sorryax"
run_runner
expect_rc 1
expect_out "$(status_line FAIL lean formal/lean/proof-ok pass)"
expect_out 'sorryAx'

new_case 'lean native_decide axiom fails'
synthetic native "info: ProofOk.lean:21:0: 'big' depends on axioms: [Lean.ofReduceBool]
Build completed successfully (4 jobs)." 0
manifest 'lean formal/lean/proof-ok pass'
extra_env="STUB_LAKE=${work}/synthetic-native"
run_runner
expect_rc 1
expect_out "$(status_line FAIL lean formal/lean/proof-ok pass)"
expect_out 'Lean.ofReduceBool'

new_case 'lean build without any axiom report fails'
grep -v 'axioms' "${captured}/lake-pass.out" >"${work}/synthetic-noaxioms.out"
printf '0\n' >"${work}/synthetic-noaxioms.exit"
manifest 'lean formal/lean/proof-ok pass'
extra_env="STUB_LAKE=${work}/synthetic-noaxioms"
run_runner
expect_rc 1
expect_out "$(status_line FAIL lean formal/lean/proof-ok pass)"
expect_out 'no axiom report'

new_case 'lean axiom list wrapped over several lines is parsed whole'
synthetic wrapped "info: ProofOk.lean:21:0: 'sumTo_formula' depends on axioms: [propext,
  Classical.choice,
  Quot.sound]
info: ProofOk.lean:22:0: 'sumTo_ten' does not depend on any axioms
info: ProofOk.lean:23:0: 'sumTo_mono' does not depend on any axioms
Build completed successfully (4 jobs)." 0
manifest 'lean formal/lean/proof-ok pass'
extra_env="STUB_LAKE=${work}/synthetic-wrapped"
run_runner
expect_rc 0
expect_out "$(status_line PASS lean formal/lean/proof-ok pass)"

new_case 'lean extra axiom on a wrapped continuation line fails'
synthetic wrapped-bad "info: ProofOk.lean:21:0: 'sumTo_formula' depends on axioms: [propext,
  Classical.choice,
  Quot.sound,
  extra_axiom]
Build completed successfully (4 jobs)." 0
manifest 'lean formal/lean/proof-ok pass'
extra_env="STUB_LAKE=${work}/synthetic-wrapped-bad"
run_runner
expect_rc 1
expect_out "$(status_line FAIL lean formal/lean/proof-ok pass)"
expect_out 'extra_axiom'

new_case 'lean build failure without a diagnostic is an error'
synthetic lake-broken 'error: unknown target `Nope`' 1
manifest 'lean formal/lean/proof-ok violation'
extra_env="STUB_LAKE=${work}/synthetic-lake-broken"
run_runner
expect_rc 1
expect_out "$(status_line ERROR lean formal/lean/proof-ok violation)"

new_case 'lean custom axiom in a theorem with no #print axioms of its own is a violation'
manifest 'lean formal/lean/proof-axiom-unaudited pass'
extra_env='STUB_LAKE=lake-axiom-unaudited'
run_runner
expect_rc 1
expect_out "$(status_line FAIL lean formal/lean/proof-axiom-unaudited pass)"
expect_out 'ProofAxiomUnaudited.lean:5: axiom'

new_case 'lean custom axiom in an unaudited theorem is an expected violation'
manifest 'lean formal/lean/proof-axiom-unaudited violation'
extra_env='STUB_LAKE=lake-axiom-unaudited'
run_runner
expect_rc 0
expect_out "$(status_line PASS lean formal/lean/proof-axiom-unaudited violation)"

new_case 'lean implemented_by with a clean build is a violation'
manifest 'lean formal/lean/proof-unsafe pass'
extra_env='STUB_LAKE=lake-unsafe'
run_runner
expect_rc 1
expect_out "$(status_line FAIL lean formal/lean/proof-unsafe pass)"
expect_out 'ProofUnsafe.lean:7: implemented_by'

new_case 'lean implemented_by is an expected violation'
manifest 'lean formal/lean/proof-unsafe violation'
extra_env='STUB_LAKE=lake-unsafe'
run_runner
expect_rc 0
expect_out "$(status_line PASS lean formal/lean/proof-unsafe violation)"

while IFS='|' read -r token_label token_source; do
  new_case "lean ${token_label} in a module the build never reached fails a pass row"
  printf '%s\n' 'def alreadyFine := 1' '' "${token_source}" >"${project}/formal/lean/proof-ok/Extra.lean"
  manifest 'lean formal/lean/proof-ok pass'
  extra_env='STUB_LAKE=lake-pass'
  run_runner
  expect_rc 1
  expect_out "$(status_line FAIL lean formal/lean/proof-ok pass)"
  expect_text "formal/lean/proof-ok/Extra.lean:3: ${token_label}"
  expect_no_out '^PASS'

  new_case "lean ${token_label} in a module the build never reached satisfies a violation row"
  printf '%s\n' 'def alreadyFine := 1' '' "${token_source}" >"${project}/formal/lean/proof-ok/Extra.lean"
  manifest 'lean formal/lean/proof-ok violation'
  extra_env='STUB_LAKE=lake-pass'
  run_runner
  expect_rc 0
  expect_out "$(status_line PASS lean formal/lean/proof-ok violation)"
done <<'TOKENS'
axiom|axiom extraFact : 1 = 1
axiom|private axiom hiddenFact : 1 = 1
axiom|@[simp] axiom tagged : 1 = 1
sorry|theorem extra : 1 = 1 := sorry
sorry|theorem extra : 1 = 1 := by sorry
native_decide|theorem extra : 1 = 1 := by native_decide
decide +native|theorem extra : 1 = 1 := by decide +native
implemented_by|@[implemented_by Nat.succ] def extra (n : Nat) : Nat := n + 1
extern|@[extern "lean_nat_succ"] opaque extra (n : Nat) : Nat
TOKENS

new_case 'lean comments, strings, and lookalike names are not flagged'
cat >"${project}/formal/lean/proof-ok/Extra.lean" <<'LEAN'
-- axiom sorry native_decide implemented_by extern
/- block comment: axiom
   /- nested sorry -/ still inside the outer comment: native_decide -/
/-- doc comment with extern -/
def note := "axiom sorry native_decide implemented_by extern /- not a comment"
def quoted := "escaped \" quote then axiom"
def sorry_free := 1
def my_axiom := 2
def externalize := 3
def implemented_by_hand := 4
def native_decider := 5
theorem axioms_listed : True := trivial
#print axioms axioms_listed
def plain := 'x'
def after := 6
LEAN
lean_log_with lookalike "info: Extra.lean:14:0: 'axioms_listed' does not depend on any axioms"
manifest 'lean formal/lean/proof-ok pass'
extra_env="STUB_LAKE=${work}/synthetic-lookalike"
run_runner
expect_rc 0
expect_out "$(status_line PASS lean formal/lean/proof-ok pass)"

new_case 'lean token after a char literal holding a quote is still flagged'
printf '%s\n' "def quoteChar := '\"'" 'axiom afterQuote : 1 = 1' >"${project}/formal/lean/proof-ok/Extra.lean"
manifest 'lean formal/lean/proof-ok pass'
extra_env='STUB_LAKE=lake-pass'
run_runner
expect_rc 1
expect_out "$(status_line FAIL lean formal/lean/proof-ok pass)"
expect_out 'Extra.lean:2: axiom'

new_case 'lean token on the line after a multi-line string is flagged'
printf '%s\n' 'def banner := "first' 'second"' 'axiom afterString : 1 = 1' >"${project}/formal/lean/proof-ok/Extra.lean"
manifest 'lean formal/lean/proof-ok pass'
extra_env='STUB_LAKE=lake-pass'
run_runner
expect_rc 1
expect_out 'Extra.lean:3: axiom'

new_case 'lean sources under .lake are not scanned'
mkdir -p "${project}/formal/lean/proof-ok/.lake/packages/dep"
printf '%s\n' 'axiom depAxiom : True' >"${project}/formal/lean/proof-ok/.lake/packages/dep/Dep.lean"
manifest 'lean formal/lean/proof-ok pass'
extra_env='STUB_LAKE=lake-pass'
run_runner
expect_rc 0
expect_out "$(status_line PASS lean formal/lean/proof-ok pass)"

new_case 'lean sources in a nested directory are scanned'
mkdir -p "${project}/formal/lean/proof-ok/Model/Deep"
printf '%s\n' 'axiom deepAxiom : True' >"${project}/formal/lean/proof-ok/Model/Deep/Facts.lean"
manifest 'lean formal/lean/proof-ok pass'
extra_env='STUB_LAKE=lake-pass'
run_runner
expect_rc 1
expect_out 'Model/Deep/Facts.lean:1: axiom'

for capture in lake-syntax lake-comment lake-unknown lake-unknown-quoted; do
  for row_expect in violation pass; do
    new_case "lean ${capture} is an error on a ${row_expect} row, never an expected violation"
    manifest "lean formal/lean/proof-ok ${row_expect}"
    extra_env="STUB_LAKE=${capture}"
    run_runner
    expect_rc 1
    expect_out "$(status_line ERROR lean formal/lean/proof-ok "${row_expect}")"
    expect_no_out '^PASS'
  done
done

synthetic mixed-parse-and-proof "$(cat "${captured}/lake-syntax.out")" 1
sed 's/^error: build failed$/error: ProofSyntax.lean:2:2: unsolved goals\
error: build failed/' "${work}/synthetic-mixed-parse-and-proof.out" >"${work}/synthetic-mixed-parse-and-proof.tmp"
mv "${work}/synthetic-mixed-parse-and-proof.tmp" "${work}/synthetic-mixed-parse-and-proof.out"
new_case 'lean parse error alongside a proof failure is an error under expect violation'
manifest 'lean formal/lean/proof-ok violation'
extra_env="STUB_LAKE=${work}/synthetic-mixed-parse-and-proof"
run_runner
expect_rc 1
expect_out "$(status_line ERROR lean formal/lean/proof-ok violation)"
expect_no_out '^PASS'

synthetic infra-with-proof "$(cat "${captured}/lake-proof-error.out")
error: failed to fetch dependency batteries" 1
new_case 'lean infrastructure error alongside a proof failure is an error under expect violation'
manifest 'lean formal/lean/proof-ok violation'
extra_env="STUB_LAKE=${work}/synthetic-infra-with-proof"
run_runner
expect_rc 1
expect_out "$(status_line ERROR lean formal/lean/proof-ok violation)"
expect_out 'failed to fetch dependency'
expect_no_out '^PASS'

new_case 'lean proof failure is an expected violation'
manifest 'lean formal/lean/proof-error violation'
extra_env='STUB_LAKE=lake-proof-error'
run_runner
expect_rc 0
expect_out "$(status_line PASS lean formal/lean/proof-error violation)"

new_case 'lean proof failure on a pass row fails'
manifest 'lean formal/lean/proof-error pass'
extra_env='STUB_LAKE=lake-proof-error'
run_runner
expect_rc 1
expect_out "$(status_line FAIL lean formal/lean/proof-error pass)"
expect_out 'Tactic `decide` proved'

for capture in lake-lint; do
  for row_expect in violation pass; do
    new_case "lean linter warning alone fails a ${row_expect} row and is not a violation"
    manifest "lean formal/lean/proof-lint ${row_expect}"
    extra_env="STUB_LAKE=${capture}"
    run_runner
    expect_rc 1
    expect_out "$(status_line FAIL lean formal/lean/proof-lint "${row_expect}")"
    expect_out 'is not explicitly referenced'
    expect_no_out '^PASS'
  done
done

for variant in newline line-comment block-comment blank-lines; do
  new_case "lean decide and +native split across lines (${variant}) is flagged even when the theorem has a clean report"
  case "${variant}" in
    newline) printf '%s\n' 'theorem extra : 1 = 1 := by decide' '  +native' '#print axioms extra' >"${project}/formal/lean/proof-ok/Extra.lean" ;;
    line-comment) printf '%s\n' 'theorem extra : 1 = 1 := by decide -- note' '  +native' '#print axioms extra' >"${project}/formal/lean/proof-ok/Extra.lean" ;;
    block-comment) printf '%s\n' 'theorem extra : 1 = 1 := by decide /- first' 'second -/ +native' '#print axioms extra' >"${project}/formal/lean/proof-ok/Extra.lean" ;;
    blank-lines) printf '%s\n' 'theorem extra : 1 = 1 := by decide' '' '' '  +native' '#print axioms extra' >"${project}/formal/lean/proof-ok/Extra.lean" ;;
  esac
  lean_log_with split "info: Extra.lean:9:0: 'extra' does not depend on any axioms"
  manifest 'lean formal/lean/proof-ok pass'
  extra_env="STUB_LAKE=${work}/synthetic-split"
  run_runner
  expect_rc 1
  expect_out "$(status_line FAIL lean formal/lean/proof-ok pass)"
  expect_text 'formal/lean/proof-ok/Extra.lean:1: decide +native'
  expect_no_out '^PASS'

  new_case "lean decide and +native split across lines (${variant}) satisfies a violation row"
  case "${variant}" in
    newline) printf '%s\n' 'theorem extra : 1 = 1 := by decide' '  +native' '#print axioms extra' >"${project}/formal/lean/proof-ok/Extra.lean" ;;
    line-comment) printf '%s\n' 'theorem extra : 1 = 1 := by decide -- note' '  +native' '#print axioms extra' >"${project}/formal/lean/proof-ok/Extra.lean" ;;
    block-comment) printf '%s\n' 'theorem extra : 1 = 1 := by decide /- first' 'second -/ +native' '#print axioms extra' >"${project}/formal/lean/proof-ok/Extra.lean" ;;
    blank-lines) printf '%s\n' 'theorem extra : 1 = 1 := by decide' '' '' '  +native' '#print axioms extra' >"${project}/formal/lean/proof-ok/Extra.lean" ;;
  esac
  lean_log_with split "info: Extra.lean:9:0: 'extra' does not depend on any axioms"
  manifest 'lean formal/lean/proof-ok violation'
  extra_env="STUB_LAKE=${work}/synthetic-split"
  run_runner
  expect_rc 0
  expect_out "$(status_line PASS lean formal/lean/proof-ok violation)"
done

new_case 'lean theorem without its own #print axioms fails a pass row and is named'
printf '%s\n' 'theorem extra : 1 = 1 := rfl' >"${project}/formal/lean/proof-ok/Extra.lean"
manifest 'lean formal/lean/proof-ok pass'
extra_env='STUB_LAKE=lake-pass'
run_runner
expect_rc 1
expect_out "$(status_line FAIL lean formal/lean/proof-ok pass)"
expect_text 'theorem extra'
expect_text 'Extra.lean:1'
expect_text '#print axioms'
expect_no_out '^PASS'

new_case 'lean theorem without its own #print axioms also fails a violation row when nothing else is wrong'
printf '%s\n' 'theorem extra : 1 = 1 := rfl' >"${project}/formal/lean/proof-ok/Extra.lean"
manifest 'lean formal/lean/proof-ok violation'
extra_env='STUB_LAKE=lake-pass'
run_runner
expect_rc 1
expect_out "$(status_line FAIL lean formal/lean/proof-ok violation)"
expect_text 'theorem extra'
expect_no_out '^PASS'

new_case 'lean lemma without its own #print axioms is named too'
printf '%s\n' 'lemma extra_lemma : 1 = 1 := rfl' >"${project}/formal/lean/proof-ok/Extra.lean"
manifest 'lean formal/lean/proof-ok pass'
extra_env='STUB_LAKE=lake-pass'
run_runner
expect_rc 1
expect_out "$(status_line FAIL lean formal/lean/proof-ok pass)"
expect_text 'extra_lemma'

new_case 'lean #print axioms that exists only in a comment does not audit the theorem'
printf '%s\n' 'theorem extra : 1 = 1 := rfl' '-- #print axioms extra' '/- #print axioms extra -/' >"${project}/formal/lean/proof-ok/Extra.lean"
lean_log_with commented "info: Extra.lean:2:0: 'extra' does not depend on any axioms"
manifest 'lean formal/lean/proof-ok pass'
extra_env="STUB_LAKE=${work}/synthetic-commented"
run_runner
expect_rc 1
expect_out "$(status_line FAIL lean formal/lean/proof-ok pass)"
expect_text 'theorem extra'

new_case 'lean #print axioms in the source whose report never reached the build log does not audit the theorem'
printf '%s\n' 'theorem extra : 1 = 1 := rfl' '#print axioms extra' >"${project}/formal/lean/proof-ok/Extra.lean"
manifest 'lean formal/lean/proof-ok pass'
extra_env='STUB_LAKE=lake-pass'
run_runner
expect_rc 1
expect_out "$(status_line FAIL lean formal/lean/proof-ok pass)"
expect_text 'theorem extra'

new_case 'lean theorems audited through a namespace, a private modifier, or a later print are accepted'
cat >"${project}/formal/lean/proof-ok/Extra.lean" <<'LEAN'
namespace Foo
theorem bar : 1 = 1 := rfl
private theorem baz : 2 = 2 := rfl
end Foo
@[simp] protected theorem Foo.qux : 3 = 3 := rfl
theorem
  spaced
  : 4 = 4 := rfl
theorem prime' : 5 = 5 := rfl
#print axioms Foo.bar
#print axioms Foo.baz
#print axioms
  Foo.qux
#print axioms spaced
#print axioms prime'
LEAN
lean_log_with namespaced "info: Extra.lean:9:0: 'Foo.bar' does not depend on any axioms
info: Extra.lean:10:0: '_private.Extra.0.Foo.baz' does not depend on any axioms
info: Extra.lean:11:0: 'Foo.qux' does not depend on any axioms
info: Extra.lean:13:0: 'spaced' does not depend on any axioms
info: Extra.lean:14:0: 'prime'' does not depend on any axioms"
manifest 'lean formal/lean/proof-ok pass'
extra_env="STUB_LAKE=${work}/synthetic-namespaced"
run_runner
expect_rc 0
expect_out "$(status_line PASS lean formal/lean/proof-ok pass)"

new_case 'lean unprinted root theorem is not covered by the print of a namespaced theorem with the same final name'
cat >"${project}/formal/lean/proof-ok/Extra.lean" <<'LEAN'
theorem bar : 1 = 1 := rfl
namespace Foo
theorem bar : 1 = 1 := rfl
end Foo
#print axioms Foo.bar
LEAN
lean_log_with decoy "info: Extra.lean:5:0: 'Foo.bar' does not depend on any axioms"
manifest 'lean formal/lean/proof-ok pass'
extra_env="STUB_LAKE=${work}/synthetic-decoy"
run_runner
expect_rc 1
expect_out "$(status_line FAIL lean formal/lean/proof-ok pass)"
expect_text 'theorem bar'
expect_no_out '^PASS'

new_case 'lean theorem whose name only ends like an audited one is not audited'
printf '%s\n' 'theorem xbar : 1 = 1 := rfl' 'theorem bar : 1 = 1 := rfl' '#print axioms xbar' >"${project}/formal/lean/proof-ok/Extra.lean"
lean_log_with suffix "info: Extra.lean:3:0: 'xbar' does not depend on any axioms"
manifest 'lean formal/lean/proof-ok pass'
extra_env="STUB_LAKE=${work}/synthetic-suffix"
run_runner
expect_rc 1
expect_out "$(status_line FAIL lean formal/lean/proof-ok pass)"
expect_text 'theorem bar'

new_case 'lean theorem keyword inside a comment or string is not a declaration'
cat >"${project}/formal/lean/proof-ok/Extra.lean" <<'LEAN'
-- theorem ghost : 1 = 1 := rfl
/- lemma phantom : 1 = 1 := rfl -/
def label := "theorem fake : 1 = 1"
def theorem_count := 3
LEAN
manifest 'lean formal/lean/proof-ok pass'
extra_env='STUB_LAKE=lake-pass'
run_runner
expect_rc 0
expect_out "$(status_line PASS lean formal/lean/proof-ok pass)"

new_case 'lean unknown identifier inside a proof-failure lookalike is not a proof failure'
synthetic unknown-lookalike "info: proof_error: no previous manifest, creating one from scratch
✖ [2/4] Building ProofError (169ms)
error: ProofError.lean:1:27: Unknown identifier \`«could not prove»\`
error: build failed" 1
manifest 'lean formal/lean/proof-error violation'
extra_env="STUB_LAKE=${work}/synthetic-unknown-lookalike"
run_runner
expect_rc 1
expect_out "$(status_line ERROR lean formal/lean/proof-error violation)"
expect_no_out '^PASS'

for lookalike in 'unsolved goals' 'Type mismatch' 'Tactic `decide` proved that' 'omega could not prove the goal' 'simp made no progress' 'linarith failed' 'Not a definitional equality'; do
  synthetic unknown-embedded "info: proof_error: no previous manifest, creating one from scratch
error: ProofError.lean:1:27: Unknown identifier \`${lookalike}\`
error: build failed" 1
  new_case "lean unknown identifier embedding '${lookalike}' is an error on a violation row"
  manifest 'lean formal/lean/proof-error violation'
  extra_env="STUB_LAKE=${work}/synthetic-unknown-embedded"
  run_runner
  expect_rc 1
  expect_out "$(status_line ERROR lean formal/lean/proof-error violation)"
  expect_no_out '^PASS'
done

synthetic header-lookalike "info: proof_error: no previous manifest, creating one from scratch
error: ProofError.lean:1:27: Unknown identifier \`A.lean:3:4: unsolved goals\`
error: build failed" 1
new_case 'lean message that embeds a diagnostic header is classified by its own prefix'
manifest 'lean formal/lean/proof-error violation'
extra_env="STUB_LAKE=${work}/synthetic-header-lookalike"
run_runner
expect_rc 1
expect_out "$(status_line ERROR lean formal/lean/proof-error violation)"
expect_no_out '^PASS'

synthetic unknown-beside-proof "$(cat "${captured}/lake-proof-error.out")
error: ProofError.lean:5:1: Unknown identifier \`stray\`" 1
new_case 'lean unknown identifier beside a real proof failure is an error under expect violation'
manifest 'lean formal/lean/proof-error violation'
extra_env="STUB_LAKE=${work}/synthetic-unknown-beside-proof"
run_runner
expect_rc 1
expect_out "$(status_line ERROR lean formal/lean/proof-error violation)"
expect_no_out '^PASS'

new_case 'lean known proof-failure messages are still proof failures'
for message in 'unsolved goals' 'Type mismatch' 'Tactic `rfl` failed: The left-hand side' 'Tactic `decide` proved that the proposition' 'omega could not prove the goal:' 'Not a definitional equality: the left-hand side' 'Tactic `rewrite` failed: Did not find an occurrence of the pattern' 'simp made no progress' 'linarith failed to find a contradiction'; do
  synthetic proof-kind "info: proof_error: no previous manifest, creating one from scratch
error: ProofError.lean:1:27: ${message}
info: ProofError.lean:3:0: 'impossible' depends on axioms: [sorryAx]
error: build failed" 1
  extra_env="STUB_LAKE=${work}/synthetic-proof-kind"
  manifest 'lean formal/lean/proof-error violation'
  run_runner
  expect_rc 0
  expect_out "$(status_line PASS lean formal/lean/proof-error violation)"
done

new_case 'lean missing lake gives the elan install command and installs nothing'
manifest 'lean formal/lean/proof-ok pass'
run_path=${limited_path}
run_runner
expect_rc 1
expect_out "$(status_line ERROR lean formal/lean/proof-ok pass)"
expect_out 'lake not found'
expect_out 'curl https://elan.lean-lang.org/elan-init.sh -sSf \| sh'
if [ -e "${work}/home" ]; then
  fail 'the runner created HOME content while lake was missing'
fi

new_case 'lean report for an imported theorem does not audit a namespaced local theorem with the same final name'
cat >"${project}/formal/lean/proof-ok/Unbuilt.lean" <<'LEAN'
namespace Unbuilt
theorem add_comm : False := by rfl
end Unbuilt
LEAN
printf '\n#print axioms Nat.add_comm\n' >>"${project}/formal/lean/proof-ok/ProofOk.lean"
lean_log_with importedreport "info: ProofOk.lean:25:0: 'Nat.add_comm' depends on axioms: [propext]"
manifest 'lean formal/lean/proof-ok pass'
extra_env="STUB_LAKE=${work}/synthetic-importedreport"
run_runner
expect_rc 1
expect_out "$(status_line FAIL lean formal/lean/proof-ok pass)"
expect_text 'theorem Unbuilt.add_comm'
expect_no_out '^PASS'

new_case 'lean source that lake build did not build is an error on both rows'
printf '%s\n' 'theorem stray : 1 = 1 := rfl' '#print axioms stray' >"${project}/formal/lean/proof-ok/Stray.lean"
manifest 'lean formal/lean/proof-ok pass' 'lean formal/lean/proof-ok violation'
extra_env='STUB_LAKE=lake-pass STUB_LAKE_UNBUILT=Stray'
run_runner
expect_rc 1
expect_out "$(status_line ERROR lean formal/lean/proof-ok pass)"
expect_out "$(status_line ERROR lean formal/lean/proof-ok violation)"
expect_text 'Stray.lean'
expect_no_out '^PASS'

new_case 'alloy expect inside a string literal does not count'
cat >"${project}/formal/alloy/Quoted.als" <<'ALS'
sig Node {}
check { "expect 0" = "expect 0" } for 3
run { "a//b expect 1" = "a//b expect 1" } for 3
run Witness { some Node } for 3 expect 1
ALS
manifest 'alloy formal/alloy/Quoted.als pass'
run_runner
expect_rc 1
expect_out "$(status_line FAIL alloy formal/alloy/Quoted.als pass)"
expect_text 'command without expect: check'
expect_text 'command without expect: run { "" = "" } for 3'

new_case 'lean needs no java'
manifest 'lean formal/lean/proof-ok pass'
extra_env='STUB_LAKE=lake-pass'
run_path=${no_java_path}
run_runner
expect_rc 0
expect_out "$(status_line PASS lean formal/lean/proof-ok pass)"

new_case 'checksum mismatch fails and installs nothing'
manifest 'tla formal/tla/Lock.tla pass'
extra_env='STUB_SANY=sany-ok STUB_TLC=tlc-pass'
run_runner
expect_rc 1
expect_out "$(status_line ERROR tla formal/tla/Lock.tla pass)"
expect_out 'checksum mismatch'
expect_log 'curl'
expect_log 'github.com/tlaplus/tlaplus/releases/download'
expect_no_log 'tlc2.TLC'
if [ -n "$(ls -A "${tools_dir}")" ]; then
  fail "the tools directory is not empty after a checksum mismatch: $(ls -A "${tools_dir}")"
fi

new_case 'alloy checksum mismatch fails and installs nothing'
manifest 'alloy formal/alloy/Chain.als pass'
extra_env='STUB_ALLOY=alloy-pass'
run_runner
expect_rc 1
expect_out "$(status_line ERROR alloy formal/alloy/Chain.als pass)"
expect_out 'checksum mismatch'
expect_log 'AlloyTools/org.alloytools.alloy/releases/download'
expect_no_log ' exec '
if [ -n "$(ls -A "${tools_dir}")" ]; then
  fail "the tools directory is not empty after a checksum mismatch: $(ls -A "${tools_dir}")"
fi

new_case 'download failure is an error and installs nothing'
manifest 'tla formal/tla/Lock.tla pass'
extra_env='STUB_CURL_FAIL=1 STUB_SANY=sany-ok STUB_TLC=tlc-pass'
run_runner
expect_rc 1
expect_out "$(status_line ERROR tla formal/tla/Lock.tla pass)"
expect_out 'download failed'
if [ -n "$(ls -A "${tools_dir}")" ]; then
  fail "the tools directory is not empty after a failed download: $(ls -A "${tools_dir}")"
fi

new_case 'tampered cached tla jar is deleted, downloaded again, and verified'
printf 'tampered\n' >"${tools_dir}/${tla_jar_name}"
manifest 'tla formal/tla/Lock.tla pass'
extra_env="STUB_CURL_BODY=${stub_jar_body} STUB_SANY=sany-ok STUB_TLC=tlc-pass"
run_runner
expect_rc 0
expect_out "$(status_line PASS tla formal/tla/Lock.tla pass)"
expect_log 'github.com/tlaplus/tlaplus/releases/download'
expect_log 'tlc2.TLC'
if [ "$(cat "${tools_dir}/${tla_jar_name}")" != "${stub_jar_body}" ]; then
  fail 'the tampered jar was not replaced by the downloaded one'
fi

new_case 'tampered cached tla jar with a persistently wrong download is an error and leaves nothing behind'
printf 'tampered\n' >"${tools_dir}/${tla_jar_name}"
manifest 'tla formal/tla/Lock.tla pass'
extra_env='STUB_SANY=sany-ok STUB_TLC=tlc-pass'
run_runner
expect_rc 1
expect_out "$(status_line ERROR tla formal/tla/Lock.tla pass)"
expect_out 'checksum mismatch'
expect_log 'curl'
expect_no_log 'tlc2.TLC'
expect_no_log 'tla2sany'
if [ -n "$(ls -A "${tools_dir}")" ]; then
  fail "the tools directory is not empty after a persistent mismatch: $(ls -A "${tools_dir}")"
fi

new_case 'tampered cached alloy jar is replaced while the valid tla jar is reused'
seed_jars
printf 'tampered\n' >"${tools_dir}/${alloy_jar_name}"
manifest 'tla formal/tla/Lock.tla pass' 'alloy formal/alloy/Chain.als pass'
extra_env="STUB_CURL_BODY=${stub_jar_body} STUB_SANY=sany-ok STUB_TLC=tlc-pass STUB_ALLOY=alloy-pass"
run_runner
expect_rc 0
expect_out '2 passed, 0 failed, 0 errors'
expect_log 'AlloyTools/org.alloytools.alloy/releases/download'
expect_no_log 'github.com/tlaplus/tlaplus/releases/download'

new_case 'a repaired jar is downloaded once and reused by later rows'
printf 'tampered\n' >"${tools_dir}/${tla_jar_name}"
manifest 'tla formal/tla/Lock.tla pass' 'tla formal/tla/LockBug.tla violation'
extra_env="STUB_CURL_BODY=${stub_jar_body} STUB_SANY=sany-ok STUB_TLC=tlc-pass"
run_runner
expect_log 'curl'
if [ "$(grep -c '^curl ' "${log}")" -ne 1 ]; then
  fail "expected exactly one download, saw $(grep -c '^curl ' "${log}")"
fi

new_case 'cached jar with the wrong digest is not trusted on a violation row either'
printf 'tampered\n' >"${tools_dir}/${tla_jar_name}"
manifest 'tla formal/tla/LockBug.tla violation'
extra_env='STUB_SANY=sany-ok STUB_TLC=tlc-invariant'
run_runner
expect_rc 1
expect_out "$(status_line ERROR tla formal/tla/LockBug.tla violation)"
expect_no_log 'tlc2.TLC'

new_case 'runner pins are sha-256 hex and the test patches only them'
for pin in tla_sha256 alloy_sha256; do
  pin_value=$(sed -n "s/^${pin}=//p" "${runner}")
  case "${pin_value}" in
    *[!0-9a-f]* | '') fail "${pin} is not lowercase hex: ${pin_value}" ;;
  esac
  if [ "${#pin_value}" -ne 64 ]; then
    fail "${pin} is not 64 characters"
  fi
done
changed_lines=$(diff "${runner}" "${project}/formal/verify.sh" | grep -c '^>' || true)
if [ "${changed_lines}" -ne 2 ]; then
  fail "the test patched ${changed_lines} lines of the runner, expected 2"
fi

new_case 'cached tools are reused without downloading'
seed_jars
manifest 'tla formal/tla/Lock.tla pass' 'alloy formal/alloy/Chain.als pass'
extra_env='STUB_SANY=sany-ok STUB_TLC=tlc-pass STUB_ALLOY=alloy-pass'
run_runner
expect_rc 0
expect_out '2 passed, 0 failed, 0 errors'
expect_no_log 'curl'

new_case 'missing java is a clear error'
manifest 'tla formal/tla/Lock.tla pass'
seed_jars
run_path=${no_java_path}
run_runner
expect_rc 1
expect_out "$(status_line ERROR tla formal/tla/Lock.tla pass)"
expect_out 'java 17 or newer is required'
expect_out 'not found'
expect_no_log 'curl'

new_case 'old java 11 is rejected'
manifest 'tla formal/tla/Lock.tla pass'
seed_jars
extra_env='STUB_JAVA_VERSION=java11'
run_runner
expect_rc 1
expect_out "$(status_line ERROR tla formal/tla/Lock.tla pass)"
expect_out 'java 17 or newer is required'
expect_out '11'
expect_no_log 'tlc2.TLC'

new_case 'old java 1.8 is rejected'
manifest 'alloy formal/alloy/Chain.als pass'
seed_jars
extra_env='STUB_JAVA_VERSION=java8'
run_runner
expect_rc 1
expect_out 'java 17 or newer is required'
expect_no_log ' exec '

new_case 'java 17 is accepted'
manifest 'tla formal/tla/Lock.tla pass'
seed_jars
extra_env='STUB_JAVA_VERSION=java17 STUB_SANY=sany-ok STUB_TLC=tlc-pass'
run_runner
expect_rc 0

new_case 'mixed manifest reports each outcome and exits 1 on any miss'
seed_jars
manifest 'tla formal/tla/Lock.tla pass' 'alloy formal/alloy/ChainBug.als pass' 'lean formal/lean/proof-ok pass'
extra_env='STUB_SANY=sany-ok STUB_TLC=tlc-pass STUB_ALLOY=alloy-check-sat STUB_LAKE=lake-pass'
run_runner
expect_rc 1
expect_out "$(status_line PASS tla formal/tla/Lock.tla pass)"
expect_out "$(status_line FAIL alloy formal/alloy/ChainBug.als pass)"
expect_out "$(status_line PASS lean formal/lean/proof-ok pass)"
expect_out '2 passed, 1 failed, 0 errors'

if [ "${failed}" -ne 0 ]; then
  exit 1
fi

printf 'Formal verification runner checks passed for %s cases covering manifest errors, TLA+, Alloy, Lean, tool downloads, and Java and Lake preflight.\n' "${case_number}"
