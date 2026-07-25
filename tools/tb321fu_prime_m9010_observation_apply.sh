#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  tb321fu_prime_m9010_observation_apply.sh --session-dir DIR --playback-mode MODE [fields]

Apply reviewed Prime M9.010 human observation fields to a generated observation
session env, then run the session readiness checker. MODE is streaming,
downloaded, or new-download. Unspecified fields are left unchanged.

Common fields:
  --prime-restarted-after-debug-state-change yes
  --prime-foreground-playback yes
  --video-visible yes
  --audio-present yes
  --playback-quality-observed VALUE
  --black-screen-seen no
  --noise-or-static-seen no
  --hang-or-reboot-seen no
  --abnormal-heat-seen no
  --exit-navigation-tested yes
  --exit-navigation-method-observed VALUE
  --exit-navigation-result-observed VALUE
  --exit-navigation-black-screen-seen no
  --exit-navigation-noise-or-static-seen no
  --exit-navigation-display-corruption-seen no
  --exit-navigation-hang-or-reboot-seen no
  --exit-navigation-abnormal-heat-seen no
  --title-or-content-class-notes VALUE
  --human-notes VALUE

Downloaded/new-download fields:
  --download-quality-setting-observed VALUE
  --download-size-observed VALUE
  --download-quality-label VALUE

Options:
  --require-ready      Exit 10 unless both session envs are ready after update.
  --allow-synthetic-fixture
                       Only for tooling smoke fixtures.
  -h, --help

This helper edits local session env files only. It does not run adb/fastboot,
launch apps, start playback, build, flash, reboot, wipe data, transfer packet
evidence, or run the final closure audit.
EOF
}

session_dir=""
playback_mode=""
require_ready=0
allow_synthetic_fixture=0
declare -a updates=()

add_update() {
  local key="$1"
  local value="$2"
  updates+=("${key}=${value}")
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --session-dir)
      session_dir="${2:?missing value for --session-dir}"
      shift 2
      ;;
    --playback-mode)
      playback_mode="${2:?missing value for --playback-mode}"
      shift 2
      ;;
    --prime-restarted-after-debug-state-change)
      add_update prime_restarted_after_debug_state_change "${2:?missing value}"
      shift 2
      ;;
    --prime-foreground-playback)
      add_update prime_foreground_playback "${2:?missing value}"
      shift 2
      ;;
    --video-visible)
      add_update video_visible "${2:?missing value}"
      shift 2
      ;;
    --audio-present)
      add_update audio_present "${2:?missing value}"
      shift 2
      ;;
    --playback-quality-observed)
      add_update playback_quality_observed "${2:?missing value}"
      shift 2
      ;;
    --black-screen-seen)
      add_update black_screen_seen "${2:?missing value}"
      shift 2
      ;;
    --noise-or-static-seen)
      add_update noise_or_static_seen "${2:?missing value}"
      shift 2
      ;;
    --hang-or-reboot-seen)
      add_update hang_or_reboot_seen "${2:?missing value}"
      shift 2
      ;;
    --abnormal-heat-seen)
      add_update abnormal_heat_seen "${2:?missing value}"
      shift 2
      ;;
    --exit-navigation-tested)
      add_update exit_navigation_tested "${2:?missing value}"
      shift 2
      ;;
    --exit-navigation-method-observed)
      add_update exit_navigation_method_observed "${2:?missing value}"
      shift 2
      ;;
    --exit-navigation-result-observed)
      add_update exit_navigation_result_observed "${2:?missing value}"
      shift 2
      ;;
    --exit-navigation-black-screen-seen)
      add_update exit_navigation_black_screen_seen "${2:?missing value}"
      shift 2
      ;;
    --exit-navigation-noise-or-static-seen)
      add_update exit_navigation_noise_or_static_seen "${2:?missing value}"
      shift 2
      ;;
    --exit-navigation-display-corruption-seen)
      add_update exit_navigation_display_corruption_seen "${2:?missing value}"
      shift 2
      ;;
    --exit-navigation-hang-or-reboot-seen)
      add_update exit_navigation_hang_or_reboot_seen "${2:?missing value}"
      shift 2
      ;;
    --exit-navigation-abnormal-heat-seen)
      add_update exit_navigation_abnormal_heat_seen "${2:?missing value}"
      shift 2
      ;;
    --download-quality-setting-observed)
      add_update download_quality_setting_observed "${2:?missing value}"
      shift 2
      ;;
    --download-size-observed)
      add_update download_size_observed "${2:?missing value}"
      shift 2
      ;;
    --download-quality-label)
      add_update download_quality_label "${2:?missing value}"
      shift 2
      ;;
    --title-or-content-class-notes)
      add_update title_or_content_class_notes "${2:?missing value}"
      shift 2
      ;;
    --human-notes)
      add_update human_notes "${2:?missing value}"
      shift 2
      ;;
    --require-ready)
      require_ready=1
      shift
      ;;
    --allow-synthetic-fixture)
      allow_synthetic_fixture=1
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

fail() {
  echo "$*" >&2
  exit 2
}

[[ -n "${session_dir}" ]] || fail "--session-dir is required"
[[ -d "${session_dir}" ]] || fail "session dir missing: ${session_dir}"
case "${playback_mode}" in
  streaming|downloaded|new-download) ;;
  *) fail "--playback-mode must be streaming, downloaded, or new-download" ;;
esac
[[ "${#updates[@]}" -gt 0 ]] || fail "no observation fields supplied"

streaming_env="${session_dir}/streaming_observation.review.env"
downloaded_env="${session_dir}/downloaded_observation.review.env"
readiness_command="${session_dir}/readiness_check_command.sh"
[[ -f "${streaming_env}" ]] || fail "missing streaming env: ${streaming_env}"
[[ -f "${downloaded_env}" ]] || fail "missing downloaded env: ${downloaded_env}"
[[ -x "${readiness_command}" ]] || fail "missing executable readiness command: ${readiness_command}"

target_env="${streaming_env}"
if [[ "${playback_mode}" != "streaming" ]]; then
  target_env="${downloaded_env}"
  add_update playback_mode "${playback_mode}"
fi

validate_key_value() {
  local key="$1"
  local value="$2"
  case "${value}" in
    ""|pending|unknown|UNKNOWN|Unknown|tbd|TBD|null|NULL|none|None)
      fail "refusing unresolved value for ${key}: ${value}"
      ;;
  esac
  if (( ! allow_synthetic_fixture )) &&
     [[ "${value,,}" == *synthetic* || "${value,,}" == *fixture* ]]; then
    fail "synthetic/fixture value refused for ${key}: ${value}"
  fi
  if ! [[ "${value}" =~ ^[A-Za-z0-9._:@%+=,/-]+$ ]]; then
    fail "value for ${key} is not shell/env-safe; use tokens without spaces: ${value}"
  fi
}

for update in "${updates[@]}"; do
  validate_key_value "${update%%=*}" "${update#*=}"
done

timestamp="$(date +%Y%m%d_%H%M%S)"
backup="${target_env}.bak.${timestamp}"
cp "${target_env}" "${backup}"

tmp="$(mktemp "${target_env}.tmp.XXXXXX")"
awk -v updates="$(printf '%s\n' "${updates[@]}")" '
  BEGIN {
    n = split(updates, rows, "\n")
    for (i = 1; i <= n; i++) {
      if (rows[i] == "") {
        continue
      }
      key = rows[i]
      sub(/=.*/, "", key)
      value = rows[i]
      sub(/^[^=]*=/, "", value)
      vals[key] = value
      order[++order_count] = key
    }
  }
  {
    line = $0
    if (line !~ /^[[:space:]]*#/ && line ~ /^[A-Za-z0-9_]+=/) {
      key = line
      sub(/=.*/, "", key)
      if (key in vals) {
        print key "=" vals[key]
        seen[key] = 1
        next
      }
    }
    print line
  }
  END {
    for (i = 1; i <= order_count; i++) {
      key = order[i]
      if (!(key in seen)) {
        print key "=" vals[key]
      }
    }
  }
' "${target_env}" >"${tmp}"
mv "${tmp}" "${target_env}"
bash -n "${target_env}" >/dev/null || {
  cp "${backup}" "${target_env}"
  fail "updated env is not shell-parseable; restored backup: ${backup}"
}

readiness_out="${session_dir}/readiness_after_apply_${playback_mode}_${timestamp}.out"
readiness_err="${session_dir}/readiness_after_apply_${playback_mode}_${timestamp}.err"
set +e
if (( require_ready )); then
  "${readiness_command}" >"${readiness_out}" 2>"${readiness_err}"
else
  "${readiness_command}" >"${readiness_out}" 2>"${readiness_err}"
fi
readiness_rc=$?
set -e

summary="${session_dir}/apply_${playback_mode}_${timestamp}.summary.env"
cat >"${summary}" <<EOF
classification=prime_m9010_observation_apply_written
session_dir=${session_dir}
playback_mode=${playback_mode}
target_env=${target_env}
backup=${backup}
updates_count=${#updates[@]}
readiness_rc=${readiness_rc}
readiness_out=${readiness_out}
readiness_err=${readiness_err}
require_ready=${require_ready}
allow_synthetic_fixture=${allow_synthetic_fixture}
device_operation=none
adb_operation=none
fastboot_operation=none
build_operation=none
flash_operation=none
reboot_operation=none
transfer_operation=none
EOF

cat "${summary}"
printf 'readiness_result_begin\n'
cat "${readiness_out}"
printf 'readiness_result_end\n'

if (( require_ready )) && [[ "${readiness_rc}" != "0" ]]; then
  exit "${readiness_rc}"
fi
