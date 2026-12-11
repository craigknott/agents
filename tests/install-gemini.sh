#!/bin/sh

set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
repo_root=$(CDPATH= cd -- "${script_dir}/.." && pwd -P)

test_root=$(mktemp -d "${TMPDIR:-/tmp}/install-gemini-test.XXXXXX")
trap 'rm -rf "${test_root}"' EXIT HUP INT TERM

gemini_loader='@[Global Agent Defaults](~/.agents/AGENTS.md)'

set -- \
  "${repo_root}/scripts/install.sh" \
  "${repo_root}/scripts/install-gemini.sh" \
  "${repo_root}/scripts/install-common.sh"

if grep -En '/Users/|/home/|[A-Za-z]:\\Users\\' "$@"; then
  printf '%s\n' 'Machine-local path found in portable Gemini files' >&2
  exit 1
fi

if grep -En 'sk-[A-Za-z0-9_-]{20,}|gh[pousr]_[A-Za-z0-9]{20,}|-----BEGIN [A-Z ]*PRIVATE KEY-----|://[^/@[:space:]]+:[^/@[:space:]]+@' "$@"; then
  printf '%s\n' 'Possible secret found in portable Gemini files' >&2
  exit 1
fi

shared_skills="${test_root}/shared-skills"
mkdir -p "${shared_skills}/new-skill" "${shared_skills}/kept-skill" "${shared_skills}/not-a-skill"
printf '%s\n' '---' 'name: new-skill' '---' >"${shared_skills}/new-skill/SKILL.md"
printf '%s\n' '---' 'name: kept-skill' '---' >"${shared_skills}/kept-skill/SKILL.md"
AGENTS_SKILLS_DIR="${shared_skills}"
export AGENTS_SKILLS_DIR

existing_home="${test_root}/existing"
mkdir -p "${existing_home}/config/skills/kept-skill"
printf '%s\n' 'personal copy' >"${existing_home}/config/skills/kept-skill/SKILL.md"
ln -s "${shared_skills}/removed-skill" "${existing_home}/config/skills/removed-skill"
ln -s "${test_root}/elsewhere/broken" "${existing_home}/config/skills/unrelated-broken"
ln -s "${shared_skills}/../personal/missing" "${existing_home}/config/skills/escaping-broken"
printf '%s\n' '# Keep this personal instruction.' >"${existing_home}/AGENTS.md"
printf '%s\n' '{"sentinel": true}' >"${existing_home}/config/config.json"
config_before=$(cksum "${existing_home}/config/config.json")

GEMINI_CONFIG_DIR="${existing_home}" "${repo_root}/scripts/install-gemini.sh" >"${test_root}/first.txt"

grep -Fq '# Keep this personal instruction.' "${existing_home}/AGENTS.md"
test "$(grep -Fxc "${gemini_loader}" "${existing_home}/AGENTS.md")" -eq 1
test "$(cksum "${existing_home}/config/config.json")" = "${config_before}"
test "$(readlink "${existing_home}/config/skills/new-skill")" = "${shared_skills}/new-skill"
test "$(cat "${existing_home}/config/skills/kept-skill/SKILL.md")" = 'personal copy'
test ! -L "${existing_home}/config/skills/kept-skill"
grep -Fq 'Kept existing Gemini skill kept-skill' "${test_root}/first.txt"
test ! -L "${existing_home}/config/skills/removed-skill"
test -L "${existing_home}/config/skills/unrelated-broken"
test -L "${existing_home}/config/skills/escaping-broken"
test ! -e "${existing_home}/config/skills/not-a-skill"
grep -Fq 'Linked 1 shared skills in ' "${test_root}/first.txt"
grep -Fq "Updated Gemini instruction import in ${existing_home}/AGENTS.md" "${test_root}/first.txt"

home_state() {
  find "$1" -type f -exec cksum {} \; | LC_ALL=C sort
  find "$1" -type l -exec sh -c 'printf "%s -> %s\n" "$1" "$(readlink "$1")"' sh {} \; | LC_ALL=C sort
}
state_before_repeat=$(home_state "${existing_home}")
GEMINI_CONFIG_DIR="${existing_home}" "${repo_root}/scripts/install-gemini.sh" >"${test_root}/second.txt"
state_after_repeat=$(home_state "${existing_home}")
test "${state_after_repeat}" = "${state_before_repeat}"

default_home="${test_root}/default-user-home"
mkdir -p "${default_home}"
(
  unset GEMINI_CONFIG_DIR GEMINI_HOME
  HOME="${default_home}" "${repo_root}/scripts/install-gemini.sh"
) >"${test_root}/default.txt"
test "$(cat "${default_home}/.gemini/AGENTS.md")" = "${gemini_loader}"
test "$(readlink "${default_home}/.gemini/config/skills/new-skill")" = "${shared_skills}/new-skill"
test "$(grep -Fc 'Updated Gemini instruction import in ' "${test_root}/default.txt")" -eq 1

same_home="${test_root}/same-home"
mkdir -p "${same_home}"
(
  unset GEMINI_CONFIG_DIR
  HOME="${same_home}" GEMINI_HOME="${same_home}/.gemini/" "${repo_root}/scripts/install-gemini.sh"
) >"${test_root}/same.txt"
test "$(grep -Fc 'Updated Gemini instruction import in ' "${test_root}/same.txt")" -eq 1

dual_home="${test_root}/dual-home"
isolated_home="${test_root}/isolated-gemini"
mkdir -p "${dual_home}"
(
  unset GEMINI_CONFIG_DIR
  HOME="${dual_home}" GEMINI_HOME="${isolated_home}" "${repo_root}/scripts/install-gemini.sh"
) >"${test_root}/dual.txt"
test "$(cat "${dual_home}/.gemini/AGENTS.md")" = "${gemini_loader}"
test "$(cat "${isolated_home}/AGENTS.md")" = "${gemini_loader}"
test "$(readlink "${dual_home}/.gemini/config/skills/new-skill")" = "${shared_skills}/new-skill"
test "$(readlink "${isolated_home}/config/skills/new-skill")" = "${shared_skills}/new-skill"
test "$(grep -Fc 'Updated Gemini instruction import in ' "${test_root}/dual.txt")" -eq 2

rel_home="${test_root}/relative-skills"
mkdir -p "${rel_home}/config/skills"
ln -s 'shared-skills/legacy-rel' "${rel_home}/config/skills/legacy-rel"
ln -s 'shared-skills//new-skill' "${rel_home}/config/skills/new-skill"
ln -s "${shared_skills}//legacy-slash" "${rel_home}/config/skills/legacy-slash"
(
  cd "${test_root}"
  AGENTS_SKILLS_DIR='shared-skills' GEMINI_CONFIG_DIR="${rel_home}" "${repo_root}/scripts/install-gemini.sh"
) >"${test_root}/rel.txt"
test -f "${rel_home}/config/skills/new-skill/SKILL.md"
grep -Fq 'name: new-skill' "${rel_home}/config/skills/new-skill/SKILL.md"
test ! -L "${rel_home}/config/skills/legacy-rel"
GEMINI_CONFIG_DIR="${rel_home}" "${repo_root}/scripts/install-gemini.sh" >"${test_root}/rel-slash.txt"
test ! -L "${rel_home}/config/skills/legacy-slash"

dual_rel_home="${test_root}/dual-rel-home"
dual_rel_isolated="${test_root}/dual-rel-isolated"
mkdir -p "${dual_rel_home}/.gemini/config/skills" "${dual_rel_isolated}/config/skills"
ln -s 'shared-skills/new-skill' "${dual_rel_home}/.gemini/config/skills/new-skill"
ln -s 'shared-skills/new-skill' "${dual_rel_isolated}/config/skills/new-skill"
(
  unset GEMINI_CONFIG_DIR
  cd "${test_root}"
  HOME="${dual_rel_home}" GEMINI_HOME="${dual_rel_isolated}" AGENTS_SKILLS_DIR='shared-skills' \
    "${repo_root}/scripts/install-gemini.sh"
) >"${test_root}/dual-rel.txt"
test -f "${dual_rel_home}/.gemini/config/skills/new-skill/SKILL.md"
test -f "${dual_rel_isolated}/config/skills/new-skill/SKILL.md"

mkdir -p "${test_root}/nested-removable/shared/temp-skill"
printf '%s\n' '---' 'name: temp-skill' '---' >"${test_root}/nested-removable/shared/temp-skill/SKILL.md"
rm_home="${test_root}/removed-rel-dir"
(
  cd "${test_root}"
  AGENTS_SKILLS_DIR='nested-removable/shared' GEMINI_CONFIG_DIR="${rm_home}" "${repo_root}/scripts/install-gemini.sh"
) >"${test_root}/rm-first.txt"
test -f "${rm_home}/config/skills/temp-skill/SKILL.md"
rm -rf "${test_root}/nested-removable"
(
  cd "${test_root}"
  AGENTS_SKILLS_DIR='nested-removable/shared' GEMINI_CONFIG_DIR="${rm_home}" "${repo_root}/scripts/install-gemini.sh"
) >"${test_root}/rm-second.txt"
test ! -L "${rm_home}/config/skills/temp-skill"

mkdir -p "${test_root}/symlink-case/real/sub" "${test_root}/symlink-case/real/shared/physical-skill" \
  "${test_root}/symlink-case/shared/lexical-skill" "${test_root}/dash-case/-/dash-skill"
printf '%s\n' '---' 'name: physical-skill' '---' >"${test_root}/symlink-case/real/shared/physical-skill/SKILL.md"
printf '%s\n' '---' 'name: lexical-skill' '---' >"${test_root}/symlink-case/shared/lexical-skill/SKILL.md"
ln -s "${test_root}/symlink-case/real/sub" "${test_root}/symlink-case/alias"
sym_home="${test_root}/symlink-home"
(
  cd "${test_root}/symlink-case"
  AGENTS_SKILLS_DIR='alias/../shared' GEMINI_CONFIG_DIR="${sym_home}" "${repo_root}/scripts/install-gemini.sh"
) >"${test_root}/sym.txt"
test -f "${sym_home}/config/skills/physical-skill/SKILL.md"
test ! -e "${sym_home}/config/skills/lexical-skill"

printf '%s\n' '---' 'name: dash-skill' '---' >"${test_root}/dash-case/-/dash-skill/SKILL.md"
dash_home="${test_root}/dash-home"
(
  cd "${test_root}/dash-case"
  AGENTS_SKILLS_DIR='-' GEMINI_CONFIG_DIR="${dash_home}" "${repo_root}/scripts/install-gemini.sh"
) >"${test_root}/dash.txt"
test -f "${dash_home}/config/skills/dash-skill/SKILL.md"

mkdir -p "${test_root}/retarget-case/release-a/swap-skill" "${test_root}/retarget-case/release-b/swap-skill"
printf '%s\n' '---' 'name: swap-skill' 'release: a' '---' >"${test_root}/retarget-case/release-a/swap-skill/SKILL.md"
printf '%s\n' '---' 'name: swap-skill' 'release: b' '---' >"${test_root}/retarget-case/release-b/swap-skill/SKILL.md"
ln -s release-a "${test_root}/retarget-case/current"
retarget_home="${test_root}/retarget-home"
(
  cd "${test_root}/retarget-case"
  AGENTS_SKILLS_DIR='current' GEMINI_CONFIG_DIR="${retarget_home}" "${repo_root}/scripts/install-gemini.sh"
) >"${test_root}/retarget-first.txt"
grep -Fqx 'release: a' "${retarget_home}/config/skills/swap-skill/SKILL.md"
rm "${test_root}/retarget-case/current"
ln -s release-b "${test_root}/retarget-case/current"
(
  cd "${test_root}/retarget-case"
  AGENTS_SKILLS_DIR='current' GEMINI_CONFIG_DIR="${retarget_home}" "${repo_root}/scripts/install-gemini.sh"
) >"${test_root}/retarget-second.txt"
grep -Fqx 'release: b' "${retarget_home}/config/skills/swap-skill/SKILL.md"
rm "${test_root}/retarget-case/current"
ln -s release-a "${test_root}/retarget-case/current"
retarget_dot_home="${test_root}/retarget-dot-home"
(
  cd "${test_root}/retarget-case"
  AGENTS_SKILLS_DIR='current/.' GEMINI_CONFIG_DIR="${retarget_dot_home}" "${repo_root}/scripts/install-gemini.sh"
) >"${test_root}/retarget-dot-first.txt"
grep -Fqx 'release: a' "${retarget_dot_home}/config/skills/swap-skill/SKILL.md"
rm "${test_root}/retarget-case/current"
ln -s release-b "${test_root}/retarget-case/current"
(
  cd "${test_root}/retarget-case"
  AGENTS_SKILLS_DIR='current/.' GEMINI_CONFIG_DIR="${retarget_dot_home}" "${repo_root}/scripts/install-gemini.sh"
) >"${test_root}/retarget-dot-second.txt"
grep -Fqx 'release: b' "${retarget_dot_home}/config/skills/swap-skill/SKILL.md"

pack_copy="${test_root}/pack-copy"
mkdir -p "${pack_copy}/scripts"
cp "${repo_root}/AGENTS.md" "${pack_copy}/AGENTS.md"
cp "${repo_root}/scripts/install-gemini.sh" "${repo_root}/scripts/install-common.sh" "${pack_copy}/scripts/"
pack_before=$(cksum "${pack_copy}/AGENTS.md")
linked_home="${test_root}/linked-home"
mkdir -p "${linked_home}"
ln -s "${pack_copy}/AGENTS.md" "${linked_home}/AGENTS.md"
GEMINI_CONFIG_DIR="${linked_home}" sh "${pack_copy}/scripts/install-gemini.sh" >"${test_root}/linked.txt"
test "$(cksum "${pack_copy}/AGENTS.md")" = "${pack_before}"
test -L "${linked_home}/AGENTS.md"
grep -Fq "Left ${linked_home}/AGENTS.md unchanged" "${test_root}/linked.txt"
if grep -Fq "Updated Gemini instruction import in ${linked_home}/AGENTS.md" "${test_root}/linked.txt"; then
  printf '%s\n' 'Installer reported an update to a protected instruction file' >&2
  exit 1
fi
if [ -f "${test_root}/PACK-COPY/AGENTS.md" ]; then
  case_home="${test_root}/case-home"
  mkdir -p "${case_home}"
  ln -s "${test_root}/PACK-COPY/AGENTS.md" "${case_home}/AGENTS.md"
  GEMINI_CONFIG_DIR="${case_home}" sh "${pack_copy}/scripts/install-gemini.sh" >"${test_root}/case.txt"
  test "$(cksum <"${pack_copy}/AGENTS.md")" = "$(cksum <"${repo_root}/AGENTS.md")"
  grep -Fq "Left ${case_home}/AGENTS.md unchanged" "${test_root}/case.txt"
fi

stub_bin="${test_root}/stub-bin"
mkdir -p "${stub_bin}" "${test_root}/other-volume" "${test_root}/protected-volume"
printf '%s\n' '#!/bin/sh' 'printf "2 %s\n" "$3"' >"${stub_bin}/ls"
printf '%s\n' '#!/bin/sh' 'printf "%s\n" "Filesystem 512-blocks Used Available Capacity Mounted"' 'printf "stub 1 1 1 1%% %s\n" "$2"' >"${stub_bin}/df"
chmod +x "${stub_bin}/ls" "${stub_bin}/df"
(
  PATH="${stub_bin}:${PATH}"
  . "${repo_root}/scripts/install-common.sh"
  ensure_line Stub "${test_root}/other-volume/AGENTS.md" 'stub import' "${test_root}/protected-volume"
) >"${test_root}/inode.txt"
grep -Fqx 'stub import' "${test_root}/other-volume/AGENTS.md"
grep -Fq "Updated Stub instruction import in ${test_root}/other-volume/AGENTS.md" "${test_root}/inode.txt"

all_home="${test_root}/all-installers"
mkdir -p "${all_home}"
(
  unset CODEX_HOME CLAUDE_CONFIG_DIR GEMINI_CONFIG_DIR GEMINI_HOME AGENTS_SKILLS_DIR
  HOME="${all_home}" "${repo_root}/scripts/install.sh"
) >"${test_root}/all.txt"
test -f "${all_home}/.codex/AGENTS.md"
test -f "${all_home}/.claude/CLAUDE.md"
test -f "${all_home}/.gemini/AGENTS.md"
test -L "${all_home}/.gemini/config/skills/deterministic-tooling"

printf '%s\n' 'Gemini installer checks passed for existing config, shared skill links, retargeted skill folders, instruction files linked into the pack, repeat installs, default home, separate GEMINI_HOME, and install.sh.'
