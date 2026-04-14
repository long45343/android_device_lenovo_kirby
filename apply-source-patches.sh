#!/bin/bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "${script_dir}/../../.." && pwd)"

command -v patch >/dev/null 2>&1 || exit 0

apply_patch_if_needed() {
  local patch_file="$1"

  if patch -p1 -d "${repo_root}" -R --dry-run < "${patch_file}" >/dev/null 2>&1; then
    return 0
  fi

  if patch -p1 -d "${repo_root}" --dry-run < "${patch_file}" >/dev/null 2>&1; then
    patch -p1 -d "${repo_root}" < "${patch_file}" >/dev/null
  else
    echo "warning: skipped patch ${patch_file}; tree may already contain equivalent changes" >&2
  fi
}

# Cross-tree sepolicy fixes that are required for current TB321FU builds.
apply_patch_if_needed \
  "${script_dir}/patches/lineage/0001-device-qcom-sepolicy-drop-obsolete-dumpstate-vold-binder-rule.patch"

apply_patch_if_needed \
  "${script_dir}/patches/lineage/0002-device-qcom-sepolicy_vndr-sync-typec-labeling-with-202604.patch"
