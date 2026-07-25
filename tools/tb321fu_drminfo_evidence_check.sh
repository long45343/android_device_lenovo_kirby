#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_drminfo_evidence_check.sh [options]

Options:
  --env FILE   DRM Info human_visual_confirmation_template.env.
  -h, --help   Show this help.

Default file is the clean M8.861 closure-packet DRM Info evidence template.

This checker validates pass-ready DRM Info / Widevine visual evidence values.
It does not prove the UI state by itself; pair it with the DRM Info wrapper
artifact and human visual observation.
USAGE
}

packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8861_clean_20260713_184501"
env_file="${packet_dir}/drminfo/human_visual_confirmation_template.env"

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

record_fail() {
  local key="$1"
  local value="$2"
  local expected="$3"
  fail_count=$((fail_count + 1))
  printf 'FAIL\tdrminfo\t%s\tvalue=%s\texpected=%s\n' "${key}" "${value}" "${expected}"
}

record_pending() {
  local key="$1"
  pending_count=$((pending_count + 1))
  printf 'PENDING\tdrminfo\t%s\n' "${key}"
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
  require_yes "drminfo_app_visible"
  require_yes "widevine_entry_visible"
  require_yes "security_level_recorded"
  require_observed "widevine_security_level_value"
  require_yes "hdcp_info_recorded"
  require_observed "hdcp_level_value"
  require_yes "no_blank_or_broken_ui"
fi

classification="drminfo_evidence_check_pass"
if ((fail_count > 0 || pending_count > 0)); then
  classification="drminfo_evidence_check_fail"
fi

cat <<EOF
classification=${classification}
env_file=${env_file}
fail_count=${fail_count}
pending_count=${pending_count}
wrapper_artifact_required=drminfo_visual_session_artifact
packet_section=drminfo
EOF

if ((fail_count > 0 || pending_count > 0)); then
  exit 1
fi
