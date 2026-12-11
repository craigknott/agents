# shellcheck shell=sh
# Shared helpers for the installers. Source this file; it does not run on its own.

# Moves a file into the backup directory under a timestamped name, so it is never lost.
backup_file() {
  backup_source=$1
  backup_dir=$2
  mkdir -p "${backup_dir}"
  backup_target="${backup_dir}/${backup_source##*/}.$(date +%Y%m%d%H%M%S)"
  [ ! -e "${backup_target}" ] || backup_target="${backup_target}.$$"
  mv "${backup_source}" "${backup_target}"
  printf 'Backed up %s to %s\n' "${backup_source}" "${backup_target}"
}

# Installs a file. A different existing file is backed up first, so a personal file with the same name keeps its
# content; an identical one is left untouched, so repeat installs change nothing.
install_with_backup() {
  install_source=$1
  install_target=$2
  if cmp -s "${install_source}" "${install_target}"; then
    return 0
  fi
  if [ -e "${install_target}" ] || [ -L "${install_target}" ]; then
    backup_file "${install_target}" "$3"
  fi
  install -m 0644 "${install_source}" "${install_target}"
}

link_shared_skills() {
  lss_tool_label=$1
  lss_raw_dir=$2
  lss_target_dir=$3
  lss_raw_trimmed=${lss_raw_dir}

  while [ "${lss_raw_trimmed}" != "/" ] && [ "${lss_raw_trimmed%/}" != "${lss_raw_trimmed}" ]; do
    lss_raw_trimmed=${lss_raw_trimmed%/}
  done

  lss_resolved_dir=${lss_raw_trimmed}
  case ${lss_resolved_dir} in
    /*) ;;
    *)
      while [ "${lss_resolved_dir#./}" != "${lss_resolved_dir}" ]; do
        lss_resolved_dir=${lss_resolved_dir#./}
      done
      lss_prefix=.
      lss_tail=
      lss_remaining=${lss_resolved_dir}
      while [ -n "${lss_remaining}" ]; do
        case ${lss_remaining} in
          */*)
            lss_part=${lss_remaining%%/*}
            lss_remaining=${lss_remaining#*/}
            ;;
          *)
            lss_part=${lss_remaining}
            lss_remaining=
            ;;
        esac
        case ${lss_part} in
          '' | .) ;;
          ..)
            if [ -n "${lss_tail}" ]; then
              lss_prefix="${lss_prefix}/${lss_tail}/.."
            else
              lss_prefix="${lss_prefix}/.."
            fi
            lss_tail=
            ;;
          *)
            if [ -n "${lss_tail}" ]; then
              lss_tail="${lss_tail}/${lss_part}"
            else
              lss_tail=${lss_part}
            fi
            ;;
        esac
      done
      if ! lss_base=$(CDPATH= cd -P -- "${lss_prefix}" 2>/dev/null && pwd -P); then
        lss_base=$(pwd -P)
        lss_tail=${lss_resolved_dir}
      fi
      if [ -z "${lss_tail}" ]; then
        lss_resolved_dir=${lss_base}
      elif [ "${lss_base}" = "/" ]; then
        lss_resolved_dir="/${lss_tail}"
      else
        lss_resolved_dir="${lss_base}/${lss_tail}"
      fi
      ;;
  esac

  mkdir -p "${lss_target_dir}"

  for lss_link in "${lss_target_dir}"/*; do
    if [ -L "${lss_link}" ] && [ ! -e "${lss_link}" ]; then
      lss_link_target=$(readlink "${lss_link}")
      lss_link_name=${lss_link##*/}
      if [ "${lss_link_target}" = "${lss_resolved_dir}/${lss_link_name}" ] ||
        [ "${lss_link_target}" = "${lss_resolved_dir}//${lss_link_name}" ] ||
        [ "${lss_link_target}" = "${lss_raw_trimmed}/${lss_link_name}" ] ||
        [ "${lss_link_target}" = "${lss_raw_trimmed}//${lss_link_name}" ] ||
        [ "${lss_link_target}" = "${lss_raw_dir}/${lss_link_name}" ]; then
        rm -f "${lss_link}"
      fi
    fi
  done

  lss_linked_count=0
  for lss_skill_dir in "${lss_resolved_dir}"/*/; do
    [ -f "${lss_skill_dir}SKILL.md" ] || continue
    lss_skill_source=${lss_skill_dir%/}
    lss_skill_name=${lss_skill_source##*/}
    lss_skill_link="${lss_target_dir}/${lss_skill_name}"
    if [ -L "${lss_skill_link}" ] && [ "$(readlink "${lss_skill_link}")" = "${lss_skill_source}" ]; then
      lss_linked_count=$((lss_linked_count + 1))
    elif [ -e "${lss_skill_link}" ] || [ -L "${lss_skill_link}" ]; then
      printf 'Kept existing %s skill %s; it is not a link to %s\n' "${lss_tool_label}" "${lss_skill_name}" "${lss_skill_source}"
    else
      ln -s "${lss_skill_source}" "${lss_skill_link}"
      lss_linked_count=$((lss_linked_count + 1))
    fi
  done

  printf 'Linked %s shared skills in %s\n' "${lss_linked_count}" "${lss_target_dir}"
}

dir_id() {
  printf '%s %s\n' "$(ls -di -- "$1" | awk '{ print $1 }')" "$(df -P "$1" | awk 'NR == 2 { print $NF }')"
}

ensure_line() {
  el_tool_label=$1
  target_file=$2
  required_line=$3
  protected_dir=$4

  el_path=${target_file}
  el_hops=0
  while [ -L "${el_path}" ] && [ "${el_hops}" -lt 40 ]; do
    el_link=$(readlink "${el_path}")
    case ${el_link} in
      /*) el_path=${el_link} ;;
      *) el_path="$(dirname -- "${el_path}")/${el_link}" ;;
    esac
    el_hops=$((el_hops + 1))
  done
  el_dir=$(dirname -- "${el_path}")
  if [ -d "${el_dir}" ] && [ -d "${protected_dir}" ]; then
    el_protected_id=$(dir_id "${protected_dir}")
    el_walk=$(CDPATH= cd -P -- "${el_dir}" && pwd -P)
    while :; do
      if [ "$(dir_id "${el_walk}")" = "${el_protected_id}" ]; then
        printf 'Left %s unchanged; it links into %s\n' "${target_file}" "${protected_dir}"
        return 0
      fi
      [ "${el_walk}" != "/" ] || break
      el_walk=$(dirname -- "${el_walk}")
    done
  fi

  mkdir -p "$(dirname -- "${target_file}")"
  touch "${target_file}"

  if ! grep -Fqx "${required_line}" "${target_file}"; then
    if [ -s "${target_file}" ]; then
      printf '\n' >>"${target_file}"
    fi
    printf '%s\n' "${required_line}" >>"${target_file}"
  fi
  printf 'Updated %s instruction import in %s\n' "${el_tool_label}" "${target_file}"
}
