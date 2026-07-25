#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_m9053_normal_use_soak_status.sh --artifact-dir DIR [options]

Options:
  --serial SERIAL       target serial. default: HA2C5K1V
  --offline             skip adb reads and report host/artifact state only
  --output FILE         also write the env summary to FILE
  --require-completed-pass
                       exit nonzero unless the artifact is a completed 24h pass
  -h, --help

Summarize an M9.053 Prime normal-use soak artifact. This helper is read-only by
default. It does not launch apps, press keys, toggle root, reboot, flash, clear
logcat, change properties, or write closure-packet evidence.
USAGE
}

serial="HA2C5K1V"
artifact_dir=""
offline=0
output_file=""
require_completed_pass=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --artifact-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    --offline)
      offline=1
      shift
      ;;
    --output)
      output_file="${2:?missing value for --output}"
      shift 2
      ;;
    --require-completed-pass)
      require_completed_pass=1
      shift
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

if [[ -z "${artifact_dir}" ]]; then
  echo "--artifact-dir is required" >&2
  usage >&2
  exit 2
fi
if [[ ! -d "${artifact_dir}" ]]; then
  echo "artifact dir missing: ${artifact_dir}" >&2
  exit 2
fi

running_env="${artifact_dir}/RUNNING.env"
command_env="${artifact_dir}/command.env"
summary="${artifact_dir}/normal_use_soak_summary.env"
watch_dir="${artifact_dir}/prime_watch_m9053_normal_use"
watch_summary="${watch_dir}/summary.env"
machine_timeline="${watch_dir}/machine_timeline.tsv"
logcat_stream="${watch_dir}/logcat_stream_threadtime.txt"

kv_value() {
  local file="$1"
  local key="$2"
  [[ -f "${file}" ]] || return 0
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
  ' "${file}" 2>/dev/null || true
}

adb_cmd() {
  adb -s "${serial}" "$@"
}

adb_shell() {
  timeout 20s adb -s "${serial}" shell "$@" 2>/dev/null | tr -d '\r' || true
}

pid_alive() {
  local pid="$1"
  [[ "${pid}" =~ ^[0-9]+$ ]] || return 1
  ps -p "${pid}" >/dev/null 2>&1
}

ps_match_count() {
  local needle_a="$1"
  local needle_b="$2"
  ps -eo pid=,args= |
    awk -v a="${needle_a}" -v b="${needle_b}" '
      index($0, a) && index($0, b) { c++ }
      END { print c + 0 }
    '
}

timeline_first_data=""
timeline_last_data=""
if [[ -s "${machine_timeline}" ]]; then
  timeline_first_data="$(awk 'NR > 1 && NF { print; exit }' "${machine_timeline}")"
  timeline_last_data="$(awk 'NR > 1 && NF { line=$0 } END { print line }' "${machine_timeline}")"
fi

field_from_timeline() {
  local line="$1"
  local key="$2"
  awk -v key="${key}" '
    {
      for (i = 1; i <= NF; i++) {
        if ($i ~ "^" key "=") {
          sub("^" key "=", "", $i)
          print $i
          exit
        }
      }
    }
  ' <<<"${line}"
}

timeline_last_elapsed="$(awk -F'\t' 'NR > 1 && NF { value=$2 } END { print value }' "${machine_timeline}" 2>/dev/null || true)"
timeline_last_adb_state="$(awk -F'\t' 'NR > 1 && NF { value=$3 } END { print value }' "${machine_timeline}" 2>/dev/null || true)"
timeline_sample_count="$(awk 'NR > 1 && NF { c++ } END { print c + 0 }' "${machine_timeline}" 2>/dev/null || printf '0\n')"
first_boot_id="$(field_from_timeline "${timeline_first_data}" boot_id)"
last_boot_id="$(field_from_timeline "${timeline_last_data}" boot_id)"
first_sf_pid="$(field_from_timeline "${timeline_first_data}" surfaceflinger_pid)"
last_sf_pid="$(field_from_timeline "${timeline_last_data}" surfaceflinger_pid)"
first_composer_pid="$(field_from_timeline "${timeline_first_data}" composer_pid)"
last_composer_pid="$(field_from_timeline "${timeline_last_data}" composer_pid)"
first_system_server_pid="$(field_from_timeline "${timeline_first_data}" system_server_pid)"
last_system_server_pid="$(field_from_timeline "${timeline_last_data}" system_server_pid)"
last_wakefulness="$(field_from_timeline "${timeline_last_data}" wakefulness)"
last_display_state="$(field_from_timeline "${timeline_last_data}" display_state)"

boot_id_changed="unknown"
sf_pid_changed="unknown"
composer_pid_changed="unknown"
system_server_pid_changed="unknown"
if [[ -n "${first_boot_id}" && -n "${last_boot_id}" ]]; then
  [[ "${first_boot_id}" == "${last_boot_id}" ]] && boot_id_changed=0 || boot_id_changed=1
fi
if [[ -n "${first_sf_pid}" && -n "${last_sf_pid}" ]]; then
  [[ "${first_sf_pid}" == "${last_sf_pid}" ]] && sf_pid_changed=0 || sf_pid_changed=1
fi
if [[ -n "${first_composer_pid}" && -n "${last_composer_pid}" ]]; then
  [[ "${first_composer_pid}" == "${last_composer_pid}" ]] && composer_pid_changed=0 || composer_pid_changed=1
fi
if [[ -n "${first_system_server_pid}" && -n "${last_system_server_pid}" ]]; then
  [[ "${first_system_server_pid}" == "${last_system_server_pid}" ]] && system_server_pid_changed=0 || system_server_pid_changed=1
fi

running_pid="$(kv_value "${running_env}" pid)"
duration_seconds="$(kv_value "${command_env}" duration_seconds)"
interval_seconds="$(kv_value "${command_env}" interval_seconds)"
watcher_logcat_mode="$(kv_value "${command_env}" watcher_logcat_mode)"
max_logcat_bytes="$(kv_value "${command_env}" max_logcat_bytes)"
started_at="$(kv_value "${running_env}" timestamp)"
wrapper_pid_alive=0
if pid_alive "${running_pid}"; then
  wrapper_pid_alive=1
fi
watcher_process_count="$(ps_match_count "tb321fu_prime_m8952_crash_watch_collect.sh" "${watch_dir}")"
logcat_process_count="$(ps_match_count "adb -s ${serial} logcat" "${watch_dir}")"

logcat_bytes=0
if [[ -f "${logcat_stream}" ]]; then
  logcat_bytes="$(stat -c '%s' "${logcat_stream}" 2>/dev/null || printf '0')"
fi
logcat_cap_hit="unknown"
if [[ "${max_logcat_bytes}" =~ ^[0-9]+$ ]]; then
  if (( logcat_bytes >= max_logcat_bytes )); then
    logcat_cap_hit=yes
  else
    logcat_cap_hit=no
  fi
fi

adb_state="skipped_offline"
adb_uid="unknown"
boot_completed="unknown"
slot="unknown"
adb_root="unknown"
thermal_status="unknown"
battery_level="unknown"
battery_temp_c="unknown"
usb_powered="unknown"
focus="unknown"
prime_player_foreground="unknown"
if (( ! offline )); then
  adb_state="$(adb_cmd get-state 2>/dev/null || true)"
  if [[ "${adb_state}" == "device" ]]; then
    adb_uid="$(adb_shell 'id -u' | tail -n 1)"
    boot_completed="$(adb_shell 'getprop sys.boot_completed' | tail -n 1)"
    slot="$(adb_shell 'getprop ro.boot.slot_suffix' | tail -n 1)"
    adb_root="$(adb_shell 'getprop service.adb.root' | tail -n 1)"
    thermal_status="$(adb_shell 'dumpsys thermalservice 2>/dev/null | sed -n "s/.*mStatus=\\([0-9][0-9]*\\).*/\\1/p" | head -1' | tail -n 1)"
    battery_level="$(adb_shell 'dumpsys battery | sed -n "s/^[[:space:]]*level: //p" | head -1' | tail -n 1)"
    battery_temp_raw="$(adb_shell 'dumpsys battery | sed -n "s/^[[:space:]]*temperature: //p" | head -1' | tail -n 1)"
    usb_powered="$(adb_shell 'dumpsys battery | sed -n "s/^[[:space:]]*USB powered: //p" | head -1' | tail -n 1)"
    if [[ "${battery_temp_raw}" =~ ^[0-9]+$ ]]; then
      battery_temp_c="$(awk -v t="${battery_temp_raw}" 'BEGIN { printf "%.1f", t / 10 }')"
    fi
    focus="$(adb_shell 'dumpsys window 2>/dev/null | grep -E "mCurrentFocus|mFocusedApp" | head -2 | tr "\n" " " | sed "s/[[:space:]][[:space:]]*/ /g"' | sed 's/[[:space:]]*$//')"
    if grep -q 'com.amazon.avod.thirdpartyclient/com.amazon.avod.app.PlayerActivity' <<<"${focus}"; then
      prime_player_foreground=yes
    else
      prime_player_foreground=no
    fi
  fi
fi

completed_summary_present=no
completed_classification=none
promotion_ready=unknown
normal_use_hours=unknown
summary_normal_use_hours=unknown
watch_elapsed_seconds=unknown
normal_use_hours_source=missing
if [[ -f "${summary}" ]]; then
  completed_summary_present=yes
  completed_classification="$(kv_value "${summary}" classification)"
  summary_normal_use_hours="$(kv_value "${summary}" soak_hours_observed)"
  watch_elapsed_seconds="$(kv_value "${summary}" watch_elapsed_seconds)"
fi
if ! [[ "${watch_elapsed_seconds}" =~ ^[0-9]+$ ]] && [[ -f "${watch_summary}" ]]; then
  initial_uptime_seconds="$(kv_value "${watch_summary}" initial_uptime_seconds)"
  final_uptime_seconds="$(kv_value "${watch_summary}" final_uptime_seconds)"
  watch_elapsed_seconds="$(awk -v start="${initial_uptime_seconds}" -v finish="${final_uptime_seconds}" '
    BEGIN {
      if (start ~ /^[0-9]+([.][0-9]+)?$/ && finish ~ /^[0-9]+([.][0-9]+)?$/ && finish >= start) {
        printf "%.0f", finish - start
      } else {
        printf "unknown"
      }
    }
  ')"
fi
if [[ "${watch_elapsed_seconds}" =~ ^[0-9]+$ ]]; then
  normal_use_hours="$(awk -v s="${watch_elapsed_seconds}" 'BEGIN { printf "%.4f", s / 3600 }')"
  normal_use_hours_source="watch_elapsed_seconds"
elif [[ -n "${summary_normal_use_hours}" && "${summary_normal_use_hours}" != "unknown" ]]; then
  normal_use_hours="${summary_normal_use_hours}"
  normal_use_hours_source="summary_soak_hours_observed"
fi
promotion_summary="${artifact_dir}/promotion_matrix_check_normal_use_partial/summary.env"
if [[ -f "${promotion_summary}" ]]; then
  promotion_ready="$(kv_value "${promotion_summary}" promotion_ready)"
fi

classification="prime_m9053_normal_use_soak_status_attention"
status_reason="needs_review"
if [[ "${completed_summary_present}" == "yes" ]]; then
  case "${completed_classification}" in
    prime_m9053_normal_use_soak_24h_machine_pass)
      classification="prime_m9053_normal_use_soak_status_completed_pass"
      status_reason="completed_24h_pass"
      ;;
    prime_m9053_normal_use_soak_precursor_machine_pass)
      classification="prime_m9053_normal_use_soak_status_completed_precursor"
      status_reason="completed_but_not_24h"
      ;;
    *)
      classification="prime_m9053_normal_use_soak_status_completed_fail"
      status_reason="completed_nonpass_${completed_classification:-missing}"
      ;;
  esac
elif [[ "${wrapper_pid_alive}" == "1" &&
        "${watcher_process_count}" -ge 1 &&
        "${timeline_last_adb_state}" == "device" &&
        "${boot_id_changed}" == "0" &&
        "${sf_pid_changed}" == "0" &&
        "${composer_pid_changed}" == "0" &&
        "${system_server_pid_changed}" == "0" &&
        "${logcat_cap_hit}" != "yes" ]]; then
  if [[ "${offline}" == "1" || "${prime_player_foreground}" == "yes" ]]; then
    classification="prime_m9053_normal_use_soak_status_running_ok"
    status_reason="running_identity_stable"
  else
    classification="prime_m9053_normal_use_soak_status_running_attention"
    status_reason="running_but_player_not_foreground"
  fi
elif [[ "${wrapper_pid_alive}" == "0" && "${completed_summary_present}" == "no" ]]; then
  classification="prime_m9053_normal_use_soak_status_missing_summary_not_running"
  status_reason="wrapper_not_alive_and_no_summary"
fi

tmp_output="$(mktemp)"
trap 'rm -f "${tmp_output}"' EXIT
{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'classification=%s\n' "${classification}"
  printf 'status_reason=%s\n' "${status_reason}"
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'serial=%s\n' "${serial}"
  printf 'offline=%s\n' "${offline}"
  printf 'require_completed_pass=%s\n' "${require_completed_pass}"
  printf 'running_env=%s\n' "${running_env}"
  printf 'command_env=%s\n' "${command_env}"
  printf 'summary=%s\n' "${summary}"
  printf 'watch_dir=%s\n' "${watch_dir}"
  printf 'watch_summary=%s\n' "${watch_summary}"
  printf 'promotion_summary=%s\n' "${promotion_summary}"
  printf 'started_at=%s\n' "${started_at:-missing}"
  printf 'duration_seconds=%s\n' "${duration_seconds:-missing}"
  printf 'interval_seconds=%s\n' "${interval_seconds:-missing}"
  printf 'watcher_logcat_mode=%s\n' "${watcher_logcat_mode:-missing}"
  printf 'max_logcat_bytes=%s\n' "${max_logcat_bytes:-missing}"
  printf 'running_pid=%s\n' "${running_pid:-missing}"
  printf 'wrapper_pid_alive=%s\n' "${wrapper_pid_alive}"
  printf 'watcher_process_count=%s\n' "${watcher_process_count}"
  printf 'logcat_process_count=%s\n' "${logcat_process_count}"
  printf 'completed_summary_present=%s\n' "${completed_summary_present}"
  printf 'completed_classification=%s\n' "${completed_classification}"
  printf 'promotion_ready=%s\n' "${promotion_ready}"
  printf 'watch_elapsed_seconds=%s\n' "${watch_elapsed_seconds}"
  printf 'normal_use_hours=%s\n' "${normal_use_hours}"
  printf 'normal_use_hours_source=%s\n' "${normal_use_hours_source}"
  printf 'summary_normal_use_hours=%s\n' "${summary_normal_use_hours}"
  printf 'timeline_sample_count=%s\n' "${timeline_sample_count}"
  printf 'timeline_last_elapsed_seconds=%s\n' "${timeline_last_elapsed:-missing}"
  printf 'timeline_last_adb_state=%s\n' "${timeline_last_adb_state:-missing}"
  printf 'timeline_last_wakefulness=%s\n' "${last_wakefulness:-missing}"
  printf 'timeline_last_display_state=%s\n' "${last_display_state:-missing}"
  printf 'timeline_boot_id_changed=%s\n' "${boot_id_changed}"
  printf 'timeline_surfaceflinger_pid_changed=%s\n' "${sf_pid_changed}"
  printf 'timeline_composer_pid_changed=%s\n' "${composer_pid_changed}"
  printf 'timeline_system_server_pid_changed=%s\n' "${system_server_pid_changed}"
  printf 'logcat_stream=%s\n' "${logcat_stream}"
  printf 'logcat_stream_bytes=%s\n' "${logcat_bytes}"
  printf 'logcat_cap_hit=%s\n' "${logcat_cap_hit}"
  printf 'adb_state=%s\n' "${adb_state:-missing}"
  printf 'adb_shell_uid=%s\n' "${adb_uid:-missing}"
  printf 'boot_completed=%s\n' "${boot_completed:-missing}"
  printf 'slot=%s\n' "${slot:-missing}"
  printf 'adb_root=%s\n' "${adb_root:-missing}"
  printf 'thermal_status=%s\n' "${thermal_status:-missing}"
  printf 'battery_level=%s\n' "${battery_level:-missing}"
  printf 'battery_temp_c=%s\n' "${battery_temp_c:-missing}"
  printf 'usb_powered=%s\n' "${usb_powered:-missing}"
  printf 'prime_player_foreground=%s\n' "${prime_player_foreground}"
  printf 'focus=%q\n' "${focus}"
  printf 'device_operation=readonly_status_only\n'
  printf 'adb_input_operation=none\n'
  printf 'reboot_operation=none\n'
  printf 'flash_operation=none\n'
  printf 'packet_write=none\n'
  printf 'final_audit_operation=none\n'
} >"${tmp_output}"

cat "${tmp_output}"
if [[ -n "${output_file}" ]]; then
  mkdir -p "$(dirname "${output_file}")"
  cp "${tmp_output}" "${output_file}"
fi

if (( require_completed_pass )); then
  if [[ "${classification}" == "prime_m9053_normal_use_soak_status_completed_pass" ]]; then
    exit 0
  fi
  exit 10
fi

case "${classification}" in
  prime_m9053_normal_use_soak_status_running_ok|\
  prime_m9053_normal_use_soak_status_completed_pass|\
  prime_m9053_normal_use_soak_status_completed_precursor)
    exit 0
    ;;
  *)
    exit 1
    ;;
esac
