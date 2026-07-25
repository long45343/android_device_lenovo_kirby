#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: tb321fu_source_patch_stack.sh {status|check|apply|reverse-check|reverse|refresh|prepare-sync}

Inspect or apply the TB321FU-owned Lineage 23.2 source patch stack.
The helper prints patch state only; it does not print patch contents.

prepare-sync removes the exported patch from every source repo and preserves
each pre-sync HEAD under a timestamped refs/tb321fu/source-patch-stack backup
ref. It keeps a clean current HEAD, or resets a local source commit to the
manifest's recorded base commit without discarding unexported work. It fails
unless every affected source repo is clean afterward.

refresh regenerates each applied or locally extended patch against its recorded
base commit. It also preserves untracked files already named by the existing
patch. The source repo HEAD must exactly match the recorded base commit.
USAGE
}

if [[ $# -ne 1 ]]; then
  usage >&2
  exit 2
fi

mode="$1"
case "${mode}" in
  status|check|apply|reverse-check|reverse|refresh|prepare-sync) ;;
  *)
    usage >&2
    exit 2
    ;;
esac

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
device_dir="$(cd "${script_dir}/.." && pwd)"
top="$(cd "${device_dir}/../../.." && pwd)"
patch_dir="${device_dir}/source_patches/lineage-23.2"
manifest="${patch_dir}/manifest.tsv"

if [[ ! -f "${manifest}" ]]; then
  echo "missing_manifest=${manifest}" >&2
  exit 1
fi

fail_count=0
prepare_sync_stamp="$(date +%Y%m%d-%H%M%S)"
prepare_sync_ref="refs/tb321fu/source-patch-stack/pre-sync-${prepare_sync_stamp}"

patch_state() {
  local repo="$1"
  local patch="$2"
  local repo_dir="${top}/${repo}"
  local patch_abs="${patch_dir}/${patch}"

  if [[ ! -d "${repo_dir}/.git" ]]; then
    echo "missing_repo"
    return 0
  fi
  if [[ ! -f "${patch_abs}" ]]; then
    echo "missing_patch"
    return 0
  fi
  if git -C "${repo_dir}" apply --reverse --check "${patch_abs}" >/dev/null 2>&1; then
    echo "applied"
    return 0
  fi
  if git -C "${repo_dir}" apply --check "${patch_abs}" >/dev/null 2>&1; then
    echo "clean_to_apply"
    return 0
  fi
  echo "conflict"
}

if [[ "${mode}" == "refresh" ]]; then
  while IFS='|' read -r order repo patch base_commit policy note; do
    [[ -z "${order}" || "${order}" == \#* || "${order}" == "order" ]] && continue

    state="$(patch_state "${repo}" "${patch}")"
    head_commit="$(git -C "${top}/${repo}" rev-parse HEAD 2>/dev/null || true)"
    printf '%s repo=%s patch=%s base=%s head=%s policy=%s state=%s\n' \
      "${order}" "${repo}" "${patch}" "${base_commit}" "${head_commit:-missing}" \
      "${policy}" "${state}"
    if [[ "${state}" != "applied" && "${state}" != "conflict" ]] || \
       [[ "${head_commit}" != "${base_commit}" ]] || \
       ! git -C "${top}/${repo}" cat-file -e "${base_commit}^{commit}" 2>/dev/null; then
      fail_count=$((fail_count + 1))
    fi
  done < "${manifest}"

  if [[ "${fail_count}" -ne 0 ]]; then
    echo "source_patch_stack_refresh=fail phase=preflight fail_count=${fail_count}" >&2
    exit 1
  fi

  while IFS='|' read -r order repo patch base_commit policy note; do
    [[ -z "${order}" || "${order}" == \#* || "${order}" == "order" ]] && continue

    repo_dir="${top}/${repo}"
    patch_abs="${patch_dir}/${patch}"
    intent_paths=()
    while IFS=$'\t' read -r added deleted path; do
      [[ -z "${path}" ]] && continue
      if [[ -e "${repo_dir}/${path}" || -L "${repo_dir}/${path}" ]] && \
         ! git -C "${repo_dir}" ls-files --error-unmatch -- "${path}" >/dev/null 2>&1; then
        git -C "${repo_dir}" add --intent-to-add -- "${path}"
        intent_paths+=("${path}")
      fi
    done < <(git -C "${repo_dir}" apply --numstat "${patch_abs}")

    refresh_tmp="$(mktemp "${patch_abs}.refresh.XXXXXX")"
    if ! git -C "${repo_dir}" diff --check "${base_commit}" -- || \
       ! git -C "${repo_dir}" diff --binary "${base_commit}" --output="${refresh_tmp}" || \
       ! git -C "${repo_dir}" apply --reverse --check "${refresh_tmp}"; then
      [[ "${#intent_paths[@]}" -eq 0 ]] || git -C "${repo_dir}" reset -- "${intent_paths[@]}" >/dev/null
      rm -f "${refresh_tmp}"
      echo "${order} repo=${repo} state=refresh_failed" >&2
      exit 1
    fi

    mv "${refresh_tmp}" "${patch_abs}"
    [[ "${#intent_paths[@]}" -eq 0 ]] || git -C "${repo_dir}" reset -- "${intent_paths[@]}" >/dev/null
    echo "${order} repo=${repo} state=refreshed files=$(git -C "${repo_dir}" apply --numstat "${patch_abs}" | wc -l) bytes=$(stat -c %s "${patch_abs}")"
  done < "${manifest}"

  echo "source_patch_stack_refresh=pass"
  exit 0
fi

if [[ "${mode}" == "prepare-sync" ]]; then
  while IFS='|' read -r order repo patch base_commit policy note; do
    [[ -z "${order}" || "${order}" == \#* || "${order}" == "order" ]] && continue

    state="$(patch_state "${repo}" "${patch}")"
    printf '%s repo=%s patch=%s base=%s policy=%s state=%s\n' \
      "${order}" "${repo}" "${patch}" "${base_commit}" "${policy}" "${state}"
    if [[ "${state}" != "applied" ]] || \
       ! git -C "${top}/${repo}" cat-file -e "${base_commit}^{commit}" 2>/dev/null; then
      fail_count=$((fail_count + 1))
    fi
  done < "${manifest}"

  if [[ "${fail_count}" -ne 0 ]]; then
    echo "source_patch_stack_prepare-sync=fail phase=preflight fail_count=${fail_count}" >&2
    exit 1
  fi

  while IFS='|' read -r order repo patch base_commit policy note; do
    [[ -z "${order}" || "${order}" == \#* || "${order}" == "order" ]] && continue

    repo_dir="${top}/${repo}"
    patch_abs="${patch_dir}/${patch}"
    git -C "${repo_dir}" update-ref "${prepare_sync_ref}" HEAD
    git -C "${repo_dir}" apply --reverse --whitespace=nowarn "${patch_abs}"

    if [[ -z "$(git -C "${repo_dir}" status --porcelain=v1 | sed -n '1p')" ]]; then
      :
    elif git -C "${repo_dir}" diff --quiet "${base_commit}" --; then
      git -C "${repo_dir}" reset --mixed "${base_commit}" >/dev/null
    else
      echo "${order} repo=${repo} state=unexported_change_after_reverse backup_ref=${prepare_sync_ref}" >&2
      fail_count=$((fail_count + 1))
      continue
    fi

    if [[ -n "$(git -C "${repo_dir}" status --porcelain=v1 | sed -n '1p')" ]]; then
      echo "${order} repo=${repo} state=dirty_after_prepare_sync backup_ref=${prepare_sync_ref}" >&2
      fail_count=$((fail_count + 1))
    else
      echo "${order} repo=${repo} state=clean_for_sync backup_ref=${prepare_sync_ref}"
    fi
  done < "${manifest}"

  if [[ "${fail_count}" -ne 0 ]]; then
    echo "source_patch_stack_prepare-sync=fail phase=postcheck fail_count=${fail_count}" >&2
    exit 1
  fi

  echo "source_patch_stack_prepare-sync=pass backup_ref=${prepare_sync_ref}"
  exit 0
fi

while IFS='|' read -r order repo patch base_commit policy note; do
  [[ -z "${order}" || "${order}" == \#* || "${order}" == "order" ]] && continue

  state="$(patch_state "${repo}" "${patch}")"
  printf '%s repo=%s patch=%s base=%s policy=%s state=%s\n' \
    "${order}" "${repo}" "${patch}" "${base_commit}" "${policy}" "${state}"

  case "${mode}:${state}" in
    status:*) ;;
    check:applied|check:clean_to_apply) ;;
    apply:applied) ;;
    apply:clean_to_apply)
      git -C "${top}/${repo}" apply "${patch_dir}/${patch}"
      ;;
    reverse-check:applied) ;;
    reverse:applied)
      git -C "${top}/${repo}" apply --reverse --whitespace=nowarn "${patch_dir}/${patch}"
      ;;
    *)
      fail_count=$((fail_count + 1))
      ;;
  esac
done < "${manifest}"

if [[ "${fail_count}" -ne 0 ]]; then
  echo "source_patch_stack_${mode}=fail fail_count=${fail_count}" >&2
  exit 1
fi

echo "source_patch_stack_${mode}=pass"
