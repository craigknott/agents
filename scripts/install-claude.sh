#!/bin/sh

set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
agents_repo_dir=$(CDPATH= cd -- "${script_dir}/.." && pwd -P)
claude_target_dir=${CLAUDE_CONFIG_DIR:-"${HOME}/.claude"}
claude_agents_dir="${claude_target_dir}/agents"
claude_instructions_file="${claude_target_dir}/CLAUDE.md"
claude_backup_dir="${claude_target_dir}/backups/agents-pack"

. "${script_dir}/install-common.sh"

mkdir -p "${claude_agents_dir}"

agent_count=0
for agent_file in "${agents_repo_dir}"/claude/agents/*.md; do
  install_with_backup "${agent_file}" "${claude_agents_dir}/${agent_file##*/}" "${claude_backup_dir}"
  agent_count=$((agent_count + 1))
done

shared_skills_dir=${AGENTS_SKILLS_DIR:-"${agents_repo_dir}/skills"}
claude_skills_dir="${claude_target_dir}/skills"

claude_loader='@~/.agents/AGENTS.md'
ensure_line Claude "${claude_instructions_file}" "${claude_loader}" "${agents_repo_dir}"

printf 'Installed %s Claude agents in %s\n' "${agent_count}" "${claude_agents_dir}"
link_shared_skills Claude "${shared_skills_dir}" "${claude_skills_dir}"
