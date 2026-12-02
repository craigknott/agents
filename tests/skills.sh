#!/bin/sh

set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
repo_root=$(CDPATH= cd -- "${script_dir}/.." && pwd -P)

tab=$(printf '\t')
problems=0
report() {
  printf '%s: %s\n' "$1" "$2" >&2
  problems=$((problems + 1))
}

frontmatter() {
  awk 'NR == 1 { if ($0 != "---") exit 1; next } $0 == "---" { closed = 1; exit } { print }
    END { if (!closed) exit 1 }' "$1"
}

routed_skills() {
  awk '/^## / { in_skills = ($0 == "## Skills"); next }
    in_skills && match($0, /^- `[a-z0-9-]+`/) { print substr($0, 4, RLENGTH - 4) }' "$1"
}

bundled_references() {
  {
    grep -oE '\]\([^)#: ]+\)' "$1" | sed 's/^](//; s/)$//'
    grep -oE '<skill>/[A-Za-z0-9._/-]*[A-Za-z0-9_/-]' "$1" | sed 's|^<skill>/||'
  } | sort -u
}

check_skill() {
  dir=$1
  agents_md=$2
  name=${dir##*/}
  file="${dir}/SKILL.md"
  if [ ! -f "${file}" ]; then
    report "${name}" 'missing SKILL.md'
    return
  fi
  if ! meta=$(frontmatter "${file}"); then
    report "${name}" 'SKILL.md must start with a --- frontmatter block that is closed by ---'
    return
  fi
  for key in $(printf '%s\n' "${meta}" | sed -n 's/^\([A-Za-z_][A-Za-z0-9_-]*\):.*/\1/p'); do
    case ${key} in
      name | description | license | compatibility | metadata | allowed-tools) ;;
      *) report "${name}" "unknown frontmatter key: ${key}" ;;
    esac
  done
  declared=$(printf '%s\n' "${meta}" | sed -n 's/^name: *//p')
  [ "${declared}" = "${name}" ] || report "${name}" "frontmatter name '${declared}' does not match the folder name"
  if ! printf '%s' "${name}" | grep -Eq '^[a-z0-9]+(-[a-z0-9]+)*$' || [ ${#name} -gt 64 ]; then
    report "${name}" 'the name must be 1-64 lowercase letters, digits and single hyphens'
  fi
  description=$(printf '%s\n' "${meta}" | sed -n 's/^description: *//p')
  case ${description} in
    'Use when '*) ;;
    *) report "${name}" 'the description must be one line that starts with "Use when"' ;;
  esac
  [ ${#description} -le 1024 ] || report "${name}" "the description has ${#description} characters; the limit is 1024"
  case ${description} in
    *'<'* | *'>'*) report "${name}" 'the description must not contain < or >' ;;
  esac
  case ${description} in
    *': '* | *":${tab}"* | *' #'* | *"${tab}#"* | *':')
      report "${name}" 'the description must be a plain YAML scalar: no ":" or "#" next to whitespace, and no trailing ":"'
      ;;
  esac
  body_lines=$(awk 'fences >= 2 { lines++ } /^---$/ && fences < 2 { fences++ } END { print lines + 0 }' "${file}")
  [ "${body_lines}" -le 500 ] || report "${name}" "the SKILL.md body has ${body_lines} lines; the limit is 500"
  for reference in $(bundled_references "${file}"); do
    [ -e "${dir}/${reference}" ] || report "${name}" "SKILL.md refers to ${reference}, which does not exist"
  done
  routed_skills "${agents_md}" | grep -Fxq "${name}" ||
    report "${name}" "not listed in the Skills section of ${agents_md}"
}

check_skills() {
  for skill_dir in "$1"/*/; do
    [ -d "${skill_dir}" ] || continue
    check_skill "${skill_dir%/}" "$2"
  done
  for routed in $(routed_skills "$2"); do
    [ -f "$1/${routed}/SKILL.md" ] || report "${routed}" "listed in $2 but there is no $1/${routed}/SKILL.md"
  done
}

test_root=$(mktemp -d "${TMPDIR:-/tmp}/skills-test.XXXXXX")
trap 'rm -rf "${test_root}"' EXIT HUP INT TERM

make_fixture() {
  rm -rf "${test_root}/fixture"
  mkdir -p "${test_root}/fixture/skills/sample-skill/references" "${test_root}/fixture/skills/sample-skill/scripts"
  cat >"${test_root}/fixture/AGENTS.md" <<'EOF'
# Agents

## Skills

- `sample-skill`: a sample.

## Topics
EOF
  cat >"${test_root}/fixture/skills/sample-skill/SKILL.md" <<'EOF'
---
name: sample-skill
description: Use when a sample is needed.
---

Read [the guide](references/guide.md), then run `sh <skill>/scripts/run.sh`.
EOF
  : >"${test_root}/fixture/skills/sample-skill/references/guide.md"
  : >"${test_root}/fixture/skills/sample-skill/scripts/run.sh"
}

fixture_result() {
  (
    problems=0
    check_skills "${test_root}/fixture/skills" "${test_root}/fixture/AGENTS.md"
    [ "${problems}" -eq 0 ]
  ) 2>"${test_root}/fixture.err"
}

expect_rejected() {
  if fixture_result; then
    printf 'skills.sh accepted a fixture with this problem: %s\n' "$1" >&2
    exit 1
  fi
  if ! grep -Fq "$2" "${test_root}/fixture.err"; then
    printf 'skills.sh rejected the "%s" fixture without saying "%s":\n' "$1" "$2" >&2
    cat "${test_root}/fixture.err" >&2
    exit 1
  fi
}

sample="${test_root}/fixture/skills/sample-skill/SKILL.md"

make_fixture
if ! fixture_result; then
  printf 'skills.sh rejected a valid fixture:\n' >&2
  cat "${test_root}/fixture.err" >&2
  exit 1
fi

make_fixture
sed -i.bak 's/^name: sample-skill$/name: other-skill/' "${sample}"
expect_rejected 'name differs from folder' 'does not match the folder name'

make_fixture
sed -i.bak '/^description:/d' "${sample}"
expect_rejected 'missing description' 'must be one line that starts with "Use when"'

make_fixture
sed -i.bak 's/^description: .*/description: Helps with samples./' "${sample}"
expect_rejected 'description without a trigger' 'must be one line that starts with "Use when"'

make_fixture
long=$(awk 'BEGIN { while (length(s) < 1030) s = s "x"; print s }')
sed -i.bak "s/^description: .*/description: Use when ${long}/" "${sample}"
expect_rejected 'description too long' 'the limit is 1024'

make_fixture
sed -i.bak 's/^description: .*/description: Use when a <sample> is needed./' "${sample}"
expect_rejected 'angle brackets in the description' 'must not contain < or >'

make_fixture
sed -i.bak 's/^description: .*/description: Use when a label: value is needed./' "${sample}"
expect_rejected 'description that is not plain YAML' 'must be a plain YAML scalar'

make_fixture
sed -i.bak "s/^description: .*/description: Use when a key:${tab}value is needed./" "${sample}"
expect_rejected 'description with a tab after a colon' 'must be a plain YAML scalar'

make_fixture
printf '%s\n' '---' 'name: sample-skill' 'description: Use when a sample is needed.' 'triggers: sample' '---' >"${sample}"
expect_rejected 'unknown frontmatter key' 'unknown frontmatter key: triggers'

make_fixture
printf '%s\n' 'name: sample-skill' 'description: Use when a sample is needed.' >"${sample}"
expect_rejected 'no frontmatter fences' 'frontmatter block'

make_fixture
rm "${test_root}/fixture/skills/sample-skill/references/guide.md"
expect_rejected 'missing linked reference' 'refers to references/guide.md, which does not exist'

make_fixture
rm "${test_root}/fixture/skills/sample-skill/scripts/run.sh"
expect_rejected 'missing bundled script' 'refers to scripts/run.sh, which does not exist'

make_fixture
awk 'NR <= 4 { print; next } END { for (i = 0; i < 501; i++) print "line" }' "${sample}" >"${sample}.new"
mv "${sample}.new" "${sample}"
expect_rejected 'body too long' 'the limit is 500'

make_fixture
sed -i.bak 's/^- `sample-skill`.*$/- `another-skill`: missing./' "${test_root}/fixture/AGENTS.md"
expect_rejected 'skill not routed' 'not listed in the Skills section'
grep -Fq 'another-skill: listed in' "${test_root}/fixture.err" || {
  printf 'skills.sh did not report the routed skill that has no folder\n' >&2
  exit 1
}

check_skills "${repo_root}/skills" "${repo_root}/AGENTS.md"
if [ "${problems}" -ne 0 ]; then
  printf 'skills.sh found %s problems in %s/skills\n' "${problems}" "${repo_root}" >&2
  exit 1
fi

skill_count=$(find "${repo_root}/skills" -mindepth 2 -maxdepth 2 -name SKILL.md | wc -l | tr -d ' ')
printf 'Skill checks passed for %s shared skills and 13 rejected fixtures.\n' "${skill_count}"
