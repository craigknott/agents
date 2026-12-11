#!/bin/sh

set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
agents_repo_dir=$(CDPATH= cd -- "${script_dir}/.." && pwd -P)
shared_skills_dir=${AGENTS_SKILLS_DIR:-"${agents_repo_dir}/skills"}
gemini_loader='@[Global Agent Defaults](~/.agents/AGENTS.md)'

. "${script_dir}/install-common.sh"

install_gemini_target() {
  target_dir=$1
  ensure_line Gemini "${target_dir}/AGENTS.md" "${gemini_loader}" "${agents_repo_dir}"
  link_shared_skills Gemini "${shared_skills_dir}" "${target_dir}/config/skills"
}

if [ -n "${GEMINI_CONFIG_DIR:-}" ]; then
  install_gemini_target "${GEMINI_CONFIG_DIR}"
else
  default_gemini_dir="${HOME}/.gemini"
  install_gemini_target "${default_gemini_dir}"
  if [ -n "${GEMINI_HOME:-}" ]; then
    default_resolved=$(CDPATH= cd -- "${default_gemini_dir}" && pwd -P)
    mkdir -p "${GEMINI_HOME}"
    home_resolved=$(CDPATH= cd -- "${GEMINI_HOME}" && pwd -P)
    if [ "${home_resolved}" != "${default_resolved}" ]; then
      install_gemini_target "${GEMINI_HOME}"
    fi
  fi
fi
