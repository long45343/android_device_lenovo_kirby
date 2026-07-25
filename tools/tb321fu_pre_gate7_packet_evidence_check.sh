#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_pre_gate7_packet_evidence_check.sh [options]

Options:
  --packet-dir DIR   Closure packet root.
  --output-dir DIR   Write summary and captured checker output to DIR.
  -h, --help

Run the closure-packet evidence checker and pass only when all non-Gate-7 packet
gates are pass-ready and no checker warnings are present. Gate 7 may still be
pending because this helper is meant to run immediately before generating Gate 7
from the packet.

This is host-side and does not use adb, fastboot, launch apps, reboot, build,
flash, wipe data, change the device, or write into the closure packet. It writes
only its --output-dir.
USAGE
}

packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8978_20260714_062800"
output_dir=""
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
packet_checker="${script_dir}/tb321fu_closure_packet_evidence_check.sh"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --packet-dir)
      packet_dir="${2:?missing value for --packet-dir}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing value for --output-dir}"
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

[[ -x "${packet_checker}" ]] || {
  echo "missing closure packet checker: ${packet_checker}" >&2
  exit 2
}
[[ -d "${packet_dir}" ]] || {
  echo "packet dir missing: ${packet_dir}" >&2
  exit 2
}

if [[ -z "${output_dir}" ]]; then
  output_dir="/mnt/ssd2/tb321fu_image_backups/m9080_pre_gate7_packet_evidence_check_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "${output_dir}"

summary="${output_dir}/summary.env"
checker_stdout="${output_dir}/closure_packet_evidence_check.stdout"
checker_stderr="${output_dir}/closure_packet_evidence_check.stderr"
checker_output_dir="${output_dir}/closure_packet_evidence_check"

set +e
"${packet_checker}" \
  --packet-dir "${packet_dir}" \
  --output-dir "${checker_output_dir}" \
  >"${checker_stdout}" 2>"${checker_stderr}"
checker_rc=$?
set -e

kv_value() {
  local key="$1"
  awk -F= -v key="${key}" '
    $0 ~ /^[[:space:]]*#/ { next }
    $1 == key {
      sub(/^[^=]*=/, "")
      print
      found=1
      exit
    }
    END {
      if (!found) {
        exit 1
      }
    }
  ' "${checker_stdout}" 2>/dev/null || true
}

classification_raw="$(kv_value classification)"
pass_count="$(kv_value pass_count)"
fail_count="$(kv_value fail_count)"
pending_count="$(kv_value pending_count)"
warning_count="$(kv_value warning_count)"

required_gates=(prime drminfo location google_play power_thermal practical_apps safe_path)
required_pass_missing=0
required_pass_missing_csv=""
for gate in "${required_gates[@]}"; do
  if ! awk -F'\t' -v gate="${gate}" '$1 == "PASS" && $2 == gate { found=1 } END { exit found ? 0 : 1 }' "${checker_stdout}"; then
    required_pass_missing=$((required_pass_missing + 1))
    if [[ -z "${required_pass_missing_csv}" ]]; then
      required_pass_missing_csv="${gate}"
    else
      required_pass_missing_csv+=",${gate}"
    fi
  fi
done

fail_line_count="$(awk -F'\t' '$1 == "FAIL" { c++ } END { print c + 0 }' "${checker_stdout}")"
warn_line_count="$(awk -F'\t' '$1 == "WARN" { c++ } END { print c + 0 }' "${checker_stdout}")"
non_gate7_pending_count="$(awk -F'\t' '$1 == "PENDING" && $2 != "gate7" { c++ } END { print c + 0 }' "${checker_stdout}")"
gate7_pending_count="$(awk -F'\t' '$1 == "PENDING" && $2 == "gate7" { c++ } END { print c + 0 }' "${checker_stdout}")"
gate7_pass_count="$(awk -F'\t' '$1 == "PASS" && $2 == "gate7" { c++ } END { print c + 0 }' "${checker_stdout}")"
non_gate7_pending_csv="$(awk -F'\t' '$1 == "PENDING" && $2 != "gate7" { if (out == "") out=$2; else out=out "," $2 } END { print out }' "${checker_stdout}")"
fail_gate_csv="$(awk -F'\t' '$1 == "FAIL" { if (out == "") out=$2; else out=out "," $2 } END { print out }' "${checker_stdout}")"
warning_gate_csv="$(awk -F'\t' '$1 == "WARN" { if (out == "") out=$2; else out=out "," $2 } END { print out }' "${checker_stdout}")"
if [[ "${warning_count:-0}" =~ ^[0-9]+$ ]]; then
  warning_count_numeric="${warning_count}"
else
  warning_count_numeric=0
fi

classification="pre_gate7_packet_evidence_check_fail"
exit_code=1
next_action="inspect_closure_packet_evidence_failures_before_gate7"
if [[ "${fail_count:-0}" =~ ^[0-9]+$ && "${fail_count}" != "0" ]] ||
   [[ "${fail_line_count}" != "0" ]]; then
  classification="pre_gate7_packet_evidence_check_fail"
elif [[ "${warning_count_numeric}" != "0" || "${warn_line_count}" != "0" ]]; then
  classification="pre_gate7_packet_evidence_check_pending_warning"
  exit_code=10
  next_action="review_packet_warnings_before_gate7"
elif [[ "${required_pass_missing}" != "0" || "${non_gate7_pending_count}" != "0" ]]; then
  classification="pre_gate7_packet_evidence_check_pending_non_gate7"
  exit_code=10
  next_action="fix_non_gate7_packet_pending_before_gate7"
elif [[ "${gate7_pending_count}" != "0" ]]; then
  classification="pre_gate7_packet_evidence_check_pass_gate7_pending"
  exit_code=0
  next_action="generate_gate7_from_packet"
elif [[ "${gate7_pass_count}" != "0" && "${classification_raw}" == "closure_packet_evidence_check_pass" ]]; then
  classification="pre_gate7_packet_evidence_check_pass_gate7_already_ready"
  exit_code=0
  next_action="run_final_closure_audit"
else
  classification="pre_gate7_packet_evidence_check_fail_unexpected_packet_state"
  next_action="inspect_closure_packet_evidence_output"
fi

cat >"${summary}" <<EOF
timestamp=$(date -Is)
classification=${classification}
packet_dir=${packet_dir}
output_dir=${output_dir}
packet_checker=${packet_checker}
checker_stdout=${checker_stdout}
checker_stderr=${checker_stderr}
checker_output_dir=${checker_output_dir}
checker_rc=${checker_rc}
checker_classification=${classification_raw:-missing}
checker_pass_count=${pass_count:-missing}
checker_fail_count=${fail_count:-missing}
checker_pending_count=${pending_count:-missing}
checker_warning_count=${warning_count:-missing}
checker_warning_count_numeric=${warning_count_numeric}
required_pass_missing_count=${required_pass_missing}
required_pass_missing_csv=${required_pass_missing_csv:-none}
fail_line_count=${fail_line_count}
fail_gate_csv=${fail_gate_csv:-none}
warn_line_count=${warn_line_count}
warning_gate_csv=${warning_gate_csv:-none}
non_gate7_pending_count=${non_gate7_pending_count}
non_gate7_pending_csv=${non_gate7_pending_csv:-none}
gate7_pending_count=${gate7_pending_count}
gate7_pass_count=${gate7_pass_count}
next_action=${next_action}
device_operation=none
adb_operation=none
adb_input_operation=none
adb_root_toggle=none
build_operation=none
flash_operation=none
reboot_operation=none
shutdown_operation=none
packet_env_write=none
packet_evidence_sidecar_write=none
gate7_write=none
final_audit_operation=none
slot_b_recovery_change=none
EOF

find "${output_dir}" -type f ! -name sha256.txt -print0 | sort -z |
  xargs -0 sha256sum >"${output_dir}/sha256.txt"

cat "${summary}"
exit "${exit_code}"
