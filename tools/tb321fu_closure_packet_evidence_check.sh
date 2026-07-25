#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_closure_packet_evidence_check.sh [options]

Options:
  --packet-dir DIR   Closure packet root.
  --output-dir DIR   Write checker sidecar files to DIR instead of packet/evidence_check.
  -h, --help         Show this help.

Default packet root is the clean M8.861 closure packet.

This checker runs the local per-gate evidence checkers against one closure
packet. It is a pre-audit input-quality check only; it does not replace human
observation, wrapper artifacts, strict Gate 7 audit, or final closure audit.
USAGE
}

packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8861_clean_20260713_184501"
output_dir=""

while (($#)); do
  case "$1" in
    --packet-dir)
      packet_dir="${2:?missing --packet-dir value}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing --output-dir value}"
      shift 2
      ;;
    -h|--help)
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

if [[ ! -d "${packet_dir}" ]]; then
  echo "classification=closure_packet_evidence_check_fail"
  echo "packet_dir=${packet_dir}"
  echo "fail_count=1"
  echo "pending_count=0"
  echo "warning_count=0"
  echo "FAIL	packet	packet_dir	value=${packet_dir}	expected=existing_directory"
  exit 1
fi

if [[ -z "${output_dir}" ]]; then
  run_dir="${packet_dir}/evidence_check"
else
  run_dir="${output_dir}"
fi
mkdir -p "${run_dir}"

fail_count=0
pending_count=0
warning_count=0
pass_count=0

run_checker() {
  local name="$1"
  shift
  local out="${run_dir}/${name}.txt"
  set +e
  "$@" >"${out}" 2>&1
  local rc=$?
  set -e

  local classification checker_fail checker_pending checker_update_pending
  classification="$(awk -F= '$1 == "classification" { print $2; exit }' "${out}" 2>/dev/null || true)"
  checker_fail="$(awk -F= '$1 == "fail_count" { print $2; exit }' "${out}" 2>/dev/null || true)"
  checker_pending="$(awk -F= '$1 == "pending_count" { print $2; exit }' "${out}" 2>/dev/null || true)"
  checker_update_pending="$(awk -F= '$1 == "update_pending_count" { print $2; exit }' "${out}" 2>/dev/null || true)"

  if ! [[ "${checker_fail}" =~ ^[0-9]+$ ]] ||
     ! [[ "${checker_pending}" =~ ^[0-9]+$ ]]; then
    fail_count=$((fail_count + 1))
    printf 'FAIL\t%s\tmalformed_counts classification=%s rc=%s output=%s\n' \
      "${name}" "${classification:-missing}" "${rc}" "${out}"
    return 0
  fi

  if [[ "${checker_update_pending}" =~ ^[0-9]+$ ]]; then
    warning_count=$((warning_count + checker_update_pending))
  else
    checker_update_pending=0
  fi

  case "${classification}" in
    *_pass)
      if (( checker_fail == 0 && checker_pending == 0 )) && [[ "${rc}" == "0" ]]; then
        pass_count=$((pass_count + 1))
        printf 'PASS\t%s\t%s\n' "${name}" "${classification}"
      else
        printf 'FAIL\t%s\tcontradictory_pass classification=%s rc=%s output=%s\n' \
          "${name}" "${classification}" "${rc}" "${out}"
        checker_fail=$((checker_fail + 1))
      fi
      ;;
    google_play_evidence_check_install_pass_update_pending)
      if (( checker_fail == 0 && checker_pending == 0 && checker_update_pending > 0 )); then
        printf 'WARN\t%s\t%s update_pending_count=%s output=%s\n' \
          "${name}" "${classification}" "${checker_update_pending}" "${out}"
      else
        printf 'FAIL\t%s\tcontradictory_update_pending classification=%s rc=%s output=%s\n' \
          "${name}" "${classification}" "${rc}" "${out}"
        checker_fail=$((checker_fail + 1))
      fi
      ;;
    "")
      printf 'FAIL\t%s\tmissing_classification rc=%s output=%s\n' \
        "${name}" "${rc}" "${out}"
      checker_fail=$((checker_fail + 1))
      ;;
    *)
      if (( checker_fail > 0 )); then
        printf 'FAIL\t%s\t%s fail_count=%s output=%s\n' \
          "${name}" "${classification}" "${checker_fail}" "${out}"
      elif (( checker_pending > 0 )); then
        printf 'PENDING\t%s\t%s pending_count=%s output=%s\n' \
          "${name}" "${classification}" "${checker_pending}" "${out}"
      else
        printf 'FAIL\t%s\tunexpected_classification=%s rc=%s output=%s\n' \
          "${name}" "${classification}" "${rc}" "${out}"
        checker_fail=$((checker_fail + 1))
      fi
      ;;
  esac

  fail_count=$((fail_count + checker_fail))
  pending_count=$((pending_count + checker_pending))
  return 0
}

run_checker prime \
  device/lenovo/kirby/tools/tb321fu_prime_m8903_evidence_check.sh \
  --streaming "${packet_dir}/prime_streaming/human_playback_result.env" \
  --downloaded "${packet_dir}/prime_downloaded/human_playback_result.env"
run_checker drminfo \
  device/lenovo/kirby/tools/tb321fu_drminfo_evidence_check.sh \
  --env "${packet_dir}/drminfo/human_visual_confirmation_template.env"
run_checker location \
  device/lenovo/kirby/tools/tb321fu_location_evidence_check.sh \
  --env "${packet_dir}/location/human_location_closure_result.env"
run_checker google_play \
  device/lenovo/kirby/tools/tb321fu_google_play_evidence_check.sh \
  --env "${packet_dir}/google_play_language_install_update/human_play_result_template.env"
run_checker power_thermal \
  device/lenovo/kirby/tools/tb321fu_power_thermal_evidence_check.sh \
  --env "${packet_dir}/power_thermal/human_closure_result.env"
run_checker practical_apps \
  device/lenovo/kirby/tools/tb321fu_practical_apps_evidence_check.sh \
  --env "${packet_dir}/practical_apps/practical_apps_closure_result.env"
run_checker safe_path \
  device/lenovo/kirby/tools/tb321fu_safe_path_evidence_check.sh \
  --env "${packet_dir}/safe_path/human_safe_path_result.env"
run_checker gate7 \
  device/lenovo/kirby/tools/tb321fu_gate7_evidence_check.sh \
  --env "${packet_dir}/gate7/final_gate7_result.env"

classification="closure_packet_evidence_check_pass"
if ((fail_count > 0)); then
  classification="closure_packet_evidence_check_fail"
elif ((pending_count > 0)); then
  classification="closure_packet_evidence_check_pending"
elif ((warning_count > 0)); then
  classification="closure_packet_evidence_check_pass_with_update_pending"
fi

summary="${run_dir}/summary.env"
cat >"${summary}" <<EOF_SUMMARY
classification=${classification}
packet_dir=${packet_dir}
output_dir=${run_dir}
pass_count=${pass_count}
fail_count=${fail_count}
pending_count=${pending_count}
warning_count=${warning_count}
final_audit_still_required=yes
EOF_SUMMARY
cat "${summary}"

if ((fail_count > 0 || pending_count > 0)); then
  exit 1
fi
