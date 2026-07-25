#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_google_play_evidence_check.sh [options]

Options:
  --env FILE   Google Play human_play_result_template.env.
  -h, --help   Show this help.

Default file is the clean M8.861 closure-packet Google Play evidence template.

This checker validates pass-ready Google Play language/install evidence and
separately reports whether the real installed-app update portion is still
pending because Play has not offered an update yet.
USAGE
}

packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8861_clean_20260713_184501"
env_file="${packet_dir}/google_play_language_install_update/human_play_result_template.env"

while (($#)); do
  case "$1" in
    --env)
      env_file="${2:?missing --env value}"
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

get_value() {
  local file="$1"
  local key="$2"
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

is_yes() {
  case "$1" in
    yes|pass) return 0 ;;
    *) return 1 ;;
  esac
}

is_observed() {
  case "$1" in
    ""|pending|not_applicable) return 1 ;;
    *) return 0 ;;
  esac
}

fail_count=0
pending_count=0
update_pending_count=0

record_fail() {
  local key="$1"
  local value="$2"
  local expected="$3"
  fail_count=$((fail_count + 1))
  printf 'FAIL\tgoogle_play\t%s\tvalue=%s\texpected=%s\n' "${key}" "${value}" "${expected}"
}

record_pending() {
  local key="$1"
  pending_count=$((pending_count + 1))
  printf 'PENDING\tgoogle_play\t%s\n' "${key}"
}

record_update_pending() {
  local key="$1"
  update_pending_count=$((update_pending_count + 1))
  printf 'UPDATE_PENDING\tgoogle_play\t%s\n' "${key}"
}

require_yes() {
  local key="$1"
  local value
  value="$(get_value "${env_file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${key}"
    return
  fi
  if ! is_yes "${value}"; then
    record_fail "${key}" "${value}" "yes_or_pass"
  fi
}

require_observed() {
  local key="$1"
  local value
  value="$(get_value "${env_file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${key}"
    return
  fi
  if ! is_observed "${value}"; then
    record_fail "${key}" "${value}" "observed_non_empty_value"
  fi
}

if [[ ! -f "${env_file}" ]]; then
  record_fail "file" "${env_file}" "existing_env_file"
else
  require_yes "system_language_japanese"
  require_yes "play_store_ui_japanese"
  require_yes "new_install_attempted"
  require_yes "new_install_result"
  require_observed "new_install_package_observed"

  real_update_available="$(get_value "${env_file}" "real_update_available")"
  if is_yes "${real_update_available}"; then
    require_yes "update_attempted"
    require_yes "update_result"
    require_observed "updated_package_observed"
    require_observed "update_version_before_observed"
    require_observed "update_version_after_observed"
  else
    record_update_pending "real_update_available"
    record_update_pending "update_attempted"
    record_update_pending "update_result"
    record_update_pending "updated_package_observed"
    record_update_pending "update_version_before_observed"
    record_update_pending "update_version_after_observed"
  fi
fi

classification="google_play_evidence_check_pass"
if ((fail_count > 0 || pending_count > 0)); then
  classification="google_play_evidence_check_fail"
elif ((update_pending_count > 0)); then
  classification="google_play_evidence_check_install_pass_update_pending"
fi

cat <<EOF
classification=${classification}
env_file=${env_file}
fail_count=${fail_count}
pending_count=${pending_count}
update_pending_count=${update_pending_count}
real_update_available=${real_update_available:-missing}
packet_section=google_play_language_install_update
EOF

if ((fail_count > 0 || pending_count > 0)); then
  exit 1
fi
