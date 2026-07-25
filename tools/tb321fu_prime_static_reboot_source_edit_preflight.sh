#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_static_reboot_source_edit_preflight.sh --branch-plan FILE
  tb321fu_prime_static_reboot_source_edit_preflight.sh --branch-plan-dir DIR

Gate source edits for the Prime Video static/noise reboot blocker. This helper
is offline/local only. It does not use adb, fastboot, launch apps, collect
logs, build, flash, reboot, wipe, git, or mutate device state.

Exit codes:
  0  branch plan is specific enough to start a scoped source investigation
  2  branch plan is missing, incomplete, insufficient-evidence, or invalid
USAGE
}

branch_plan=""
branch_plan_dir=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --branch-plan)
      branch_plan="${2:?missing value for --branch-plan}"
      shift 2
      ;;
    --branch-plan-dir)
      branch_plan_dir="${2:?missing value for --branch-plan-dir}"
      shift 2
      ;;
    -h|--help|help)
      usage
      exit 0
      ;;
    *)
      echo "unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -n "${branch_plan_dir}" && -z "${branch_plan}" ]]; then
  branch_plan="${branch_plan_dir%/}/branch_plan.env"
fi

if [[ -z "${branch_plan}" ]]; then
  echo "--branch-plan or --branch-plan-dir is required" >&2
  usage >&2
  exit 2
fi

if [[ ! -f "${branch_plan}" ]]; then
  echo "branch plan missing: ${branch_plan}" >&2
  exit 2
fi

kv() {
  local key="$1"
  sed -n "s/^${key}=//p" "${branch_plan}" | tail -n 1
}

classification="$(kv classification)"
branch="$(kv branch)"
owner="$(kv owner)"
scope="$(kv scope)"
first_files="$(kv first_files)"
allowed_changes="$(kv allowed_changes)"
avoid_changes="$(kv avoid_changes)"
next_gate="$(kv next_gate)"
triage_classification="$(kv triage_classification)"

status="fail"
reason="branch_plan_invalid_or_incomplete"
next_action="regenerate_branch_plan_from_m8.827_triage_summary"

case "${branch}" in
  kernel_watchdog_pstore_rootcause|secure_display_composer_hwc_rootcause|display_composer_hwc_rootcause|drm_widevine_secure_codec_rootcause|thermal_power_reset_rootcause)
    if [[ "${classification}" == "prime_static_reboot_branch_plan_written" ]] &&
       [[ -n "${owner}" ]] &&
       [[ -n "${scope}" ]] &&
       [[ -n "${first_files}" ]] &&
       [[ -n "${allowed_changes}" ]] &&
       [[ -n "${avoid_changes}" ]] &&
       [[ -n "${next_gate}" ]]; then
      status="pass"
      reason="branch_plan_has_specific_owner_scope_and_next_gate"
      next_action="start_scoped_source_investigation_only_within_branch_plan"
    fi
    ;;
  insufficient_evidence_recollect)
    reason="triage_selected_insufficient_evidence_recollect"
    next_action="rerun_m8.826_post_reboot_collect_then_m8.827_triage_before_source_edits"
    ;;
  "")
    reason="branch_missing"
    next_action="regenerate_branch_plan_from_m8.827_triage_summary"
    ;;
  *)
    reason="unknown_branch"
    next_action="review_branch_plan_or_update_preflight_for_new_branch"
    ;;
esac

cat <<EOF
timestamp=$(date -Is)
classification=prime_static_reboot_source_edit_preflight_${status}
branch_plan=${branch_plan}
triage_classification=${triage_classification:-missing}
branch=${branch:-missing}
owner=${owner:-missing}
scope=${scope:-missing}
first_files=${first_files:-missing}
allowed_changes=${allowed_changes:-missing}
avoid_changes=${avoid_changes:-missing}
next_gate=${next_gate:-missing}
source_edit_preflight_status=${status}
source_edit_preflight_reason=${reason}
source_edit_preflight_next_action=${next_action}
device_operation=none
EOF

if [[ "${status}" != "pass" ]]; then
  exit 2
fi
