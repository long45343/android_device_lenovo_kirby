#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: tb321fu_closure_packet_pending_fields.sh [options]

Options:
  --packet-dir DIR   Closure packet directory.
  --section NAME     Limit output to one section.
  --pending-only     Print only pending/failed/ambiguous fields.
  --fail-on-pending  Exit non-zero if pending, fail, or missing fields exist.
  -h, --help         Show this help.

This helper is read-only. It reads packet-local env files and reports pass,
pending, fail, ambiguous, and missing field counts. It does not use adb,
fastboot, reboot, launch apps, modify packet values, or touch device state.
USAGE
}

packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8861_clean_20260713_184501"
section_filter=""
pending_only=0
fail_on_pending=0
total_pending=0
total_fail=0
total_missing=0

while (($#)); do
  case "$1" in
    --packet-dir)
      packet_dir="${2:?missing value for --packet-dir}"
      shift 2
      ;;
    --section)
      section_filter="${2:?missing value for --section}"
      shift 2
      ;;
    --pending-only)
      pending_only=1
      shift
      ;;
    --fail-on-pending)
      fail_on_pending=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

declare -A section_env=(
  [prime_streaming]="prime_streaming/human_playback_result.env"
  [prime_downloaded]="prime_downloaded/human_playback_result.env"
  [drminfo]="drminfo/human_visual_confirmation_template.env"
  [location]="location/human_location_closure_result.env"
  [google_play]="google_play_language_install_update/human_play_result_template.env"
  [power_thermal]="power_thermal/human_closure_result.env"
  [practical_apps]="practical_apps/practical_apps_closure_result.env"
  [safe_path]="safe_path/human_safe_path_result.env"
  [gate7]="gate7/final_gate7_result.env"
)

sections=(
  prime_streaming
  prime_downloaded
  drminfo
  location
  google_play
  power_thermal
  practical_apps
  safe_path
  gate7
)

expects_no_value_key() {
  case "$1" in
    black_screen_seen|noise_or_static_seen|hang_or_reboot_seen|abnormal_heat_seen|\
exit_navigation_black_screen_seen|exit_navigation_noise_or_static_seen|\
exit_navigation_display_corruption_seen|exit_navigation_hang_or_reboot_seen|\
exit_navigation_abnormal_heat_seen|gps_satellite_fix_required)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

is_status_like_key() {
  case "$1" in
    closure_status|*_positive|*_visible|*_accessible|*_bootable|*_tested|\
*_required|no_*|source_gki_recheck_positive|new_install_result|\
update_result|prime_foreground_playback|video_visible|audio_present|\
system_language_japanese|play_store_ui_japanese|new_install_attempted|\
real_update_available|update_attempted|network_provider_positive|\
fused_provider_positive|google_maps_current_marker_visible|\
security_level_recorded|hdcp_info_recorded)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

is_runtime_observed_key() {
  case "$1" in
    runtime_*_observed)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

classify_value() {
  local key="$1"
  local value="$2"
  if is_runtime_observed_key "${key}"; then
    case "${value}" in
      ""|pending|PENDING|missing|MISSING|unknown|UNKNOWN|ambiguous|AMBIGUOUS)
        printf 'pending'
        return
        ;;
      *fail*|*FAIL*|*negative*|*NEGATIVE*)
        printf 'fail'
        return
        ;;
      *)
        printf 'set'
        return
        ;;
    esac
  fi
  if expects_no_value_key "${key}"; then
    case "${value}" in
      no|NO|No|0|false|FALSE|not_seen|not-seen|not_applicable)
        printf 'pass'
        return
        ;;
    esac
  fi
  case "${value}" in
    pass|yes|positive|ok|true|1|complete)
      printf 'pass'
      ;;
    fail|failed|no|negative|false|0)
      printf 'fail'
      ;;
    pending|unknown|missing|ambiguous|"")
      printf 'pending'
      ;;
    *)
      if [[ "${value}" == *pending* || "${value}" == *unknown* || "${value}" == *ambiguous* ]]; then
        printf 'pending'
      elif [[ "${value}" == *fail* || "${value}" == *negative* ]]; then
        printf 'fail'
      elif is_status_like_key "${key}"; then
        printf 'pending'
      else
        printf 'set'
      fi
      ;;
  esac
}

is_optional_empty_key() {
  case "$1" in
    artifact_notes|human_notes|title_or_content_class_notes)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

print_section() {
  local section="$1"
  local rel="${section_env[${section}]}"
  local env_file="${packet_dir}/${rel}"

  if [[ -n "${section_filter}" && "${section}" != "${section_filter}" ]]; then
    return
  fi

  if [[ ! -f "${env_file}" ]]; then
    printf 'section=%s env=%s status=missing pass=0 set=0 pending=0 fail=0 missing=1\n' \
      "${section}" "${env_file}"
    total_missing=$((total_missing + 1))
    return
  fi

  local pass_count=0
  local set_count=0
  local pending_count=0
  local fail_count=0
  local field_count=0
  local pending_lines=()

  while IFS='=' read -r key value; do
    [[ -n "${key}" ]] || continue
    [[ "${key}" != \#* ]] || continue
    [[ "${key}" =~ ^[A-Za-z0-9_]+$ ]] || continue
    if is_optional_empty_key "${key}" && [[ -z "${value}" ]]; then
      continue
    fi
    field_count=$((field_count + 1))
    class="$(classify_value "${key}" "${value}")"
    case "${class}" in
      pass)
        pass_count=$((pass_count + 1))
        ;;
      fail)
        fail_count=$((fail_count + 1))
        pending_lines+=("${key}=${value}")
        ;;
      pending)
        pending_count=$((pending_count + 1))
        pending_lines+=("${key}=${value}")
        ;;
      set)
        set_count=$((set_count + 1))
        ;;
    esac
  done <"${env_file}"

  printf 'section=%s env=%s status=present fields=%d pass=%d set=%d pending=%d fail=%d\n' \
    "${section}" "${env_file}" "${field_count}" "${pass_count}" "${set_count}" \
    "${pending_count}" "${fail_count}"

  total_pending=$((total_pending + pending_count))
  total_fail=$((total_fail + fail_count))

  if (( pending_only )); then
    for line in "${pending_lines[@]}"; do
      printf '  %s\n' "${line}"
    done
  fi
}

if [[ -n "${section_filter}" && -z "${section_env[${section_filter}]+x}" ]]; then
  echo "unknown section: ${section_filter}" >&2
  echo "known sections: ${sections[*]}" >&2
  exit 2
fi

printf 'packet_dir=%s\n' "${packet_dir}"
printf 'device_operation=none\n'

for section in "${sections[@]}"; do
  print_section "${section}"
done

printf 'totals pending=%d fail=%d missing=%d\n' \
  "${total_pending}" "${total_fail}" "${total_missing}"

if (( fail_on_pending )) &&
   (( total_pending > 0 || total_fail > 0 || total_missing > 0 )); then
  exit 1
fi
