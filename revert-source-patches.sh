#!/bin/bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "${script_dir}/../../.." && pwd)"

command -v patch >/dev/null 2>&1 || exit 0

revert_patch_if_applied() {
  local patch_file="$1"

  if patch -p1 -d "${repo_root}" -R --dry-run < "${patch_file}" >/dev/null 2>&1; then
    patch -p1 -d "${repo_root}" -R < "${patch_file}" >/dev/null
  fi
}

revert_patch_if_applied \
  "${script_dir}/patches/lineage/0002-device-qcom-sepolicy_vndr-sync-typec-labeling-with-202604.patch"

revert_patch_if_applied \
  "${script_dir}/patches/lineage/0001-device-qcom-sepolicy-drop-obsolete-dumpstate-vold-binder-rule.patch"
