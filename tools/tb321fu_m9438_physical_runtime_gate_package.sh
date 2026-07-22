#!/usr/bin/env bash
set -euo pipefail

serial="HA2C5K1V"
artifact_dir=""
mode="prepare"

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_m9438_physical_runtime_gate_package.sh --prepare [options]
  tb321fu_m9438_physical_runtime_gate_package.sh --check --artifact-dir DIR [options]

Prepare and fail-closed check the remaining M9.437+ physical runtime
gate package. The helper itself does not flash, reboot, sideload, wipe data,
write USB roles, clear dmesg, launch apps, take photos, or perform physical
operations. It only writes host-side templates/commands under the artifact
directory, or checks a completed artifact.

Options:
  --serial SERIAL      Device serial for generated commands. Default: HA2C5K1V.
  --artifact-dir DIR   Artifact directory. Required for --check; optional for
                       --prepare.
  --prepare            Generate package templates and command script. Default.
  --check              Validate a completed package fail-closed.
  -h, --help           Show this help.
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --artifact-dir|--output-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    --prepare)
      mode="prepare"
      shift
      ;;
    --check)
      mode="check"
      shift
      ;;
    -h|--help|help)
      usage
      exit 0
      ;;
    *)
      echo "ERROR: unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "${artifact_dir}" ]]; then
  if [[ "${mode}" == "check" ]]; then
    echo "ERROR: --artifact-dir is required for --check" >&2
    exit 2
  fi
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/m9456_physical_runtime_gate_package_$(date +%Y%m%d_%H%M%S)"
fi

value_from_file() {
  local key="$1" file="$2"
  awk -F= -v key="${key}" '
    $1 == key {
      sub(/^[^=]*=/, "")
      print
      found=1
      exit
    }
    END {
      if (!found) exit 1
    }
  ' "${file}" 2>/dev/null || true
}

int_ge() {
  local actual="${1:-}" expected="${2:-0}"
  [[ "${actual}" =~ ^[0-9]+$ ]] && (( actual >= expected ))
}

is_yes() {
  case "${1:-}" in
    yes|YES|Yes|pass|PASS|Pass|true|TRUE|True|1) return 0 ;;
    *) return 1 ;;
  esac
}

is_no() {
  case "${1:-}" in
    no|NO|No|false|FALSE|False|0) return 0 ;;
    *) return 1 ;;
  esac
}

is_recorded() {
  [[ -n "${1:-}" ]] && [[ ! "${1}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not-tested|not_tested|NOT_TESTED|n/a|N/A)$ ]]
}

is_port1_result_closing() {
  [[ "${1:-}" =~ ^(pass|PASS|Pass|mapped|MAPPED|Mapped|recognized|RECOGNIZED|Recognized|no_regression|NO_REGRESSION|reclassified_[A-Za-z0-9_:-]+)$ ]]
}

is_epoch() {
  [[ "${1:-}" =~ ^[0-9]+([.][0-9]+)?$ ]]
}

num_le() {
  local left="${1:-}" right="${2:-}"
  is_epoch "${left}" && is_epoch "${right}" && \
    awk -v left="${left}" -v right="${right}" 'BEGIN { exit(left <= right ? 0 : 1) }'
}

prepare_package() {
  mkdir -p "${artifact_dir}"

  cat >"${artifact_dir}/visual_timestamps.env" <<'EOF'
# Fill from human/video observation before running the PERF helper.
lenovo_logo_first_epoch=pending
bootanimation_first_epoch=pending
lockscreen_first_epoch=pending
EOF
  cp -p -- "${artifact_dir}/visual_timestamps.env" "${artifact_dir}/visual_timestamps.env.template"

  cat >"${artifact_dir}/human_observation.env" <<'EOF'
# M9.456 remaining physical runtime gate observation.
# Use pass/fail plus concise notes. Do not include credentials, account data,
# notification bodies, scene details, or private content.

observer=pending
date_time=pending
active_slot=_a
safe_path_unchanged=yes

ui_glimpse_portrait_visible=pending
ui_glimpse_landscape_visible=pending
ui_glimpse_three_button_nav_unobscured=pending
ui_glimpse_back_or_nav_exit_ok=pending

perf_visual_timestamps_recorded=pending
lenovo_logo_first_epoch=pending
bootanimation_first_epoch=pending
lockscreen_first_epoch=pending

# If the panel visually appears stuck at Lenovo logo while ADB says Android is
# boot-complete, collect the pre-wake snapshot before short-pressing power.
# Then short-press power, collect the after-wake snapshot, and continue unless
# ADB is lost or Android is no longer boot-complete. Set
# logo_visual_discrepancy_seen=no when this class does not occur during the
# physical gate.
logo_visual_discrepancy_seen=pending
logo_visual_discrepancy_adb_booted_if_seen=not_applicable
logo_visual_discrepancy_power_wake_ok_if_seen=not_applicable
logo_visual_discrepancy_after_wake_still_logo=no
logo_visual_discrepancy_user_visible_error=none

dmesg003_credential_lock_unlock_cycle=pending
dmesg003_unlock_returns_to_user0=pending
dmesg003_user_visible_error=none

dmesg004_touch_physical=pending
dmesg004_folio_close_open=pending
dmesg004_wifi_user_visible=pending
dmesg004_cvp_cdsp_user_visible_regression=none

dmesg005_camera_still_photo=pending
dmesg005_camera_short_video=pending
dmesg005_new_media_visible=pending
dmesg005_user_visible_error=none

usb_port1_trace_completed=pending
# Closing values are pass, mapped, recognized, no_regression, or
# reclassified_<explicit_boundary>. Do not use free-form text here.
usb_port1_result=pending
usb_port1_user_visible_error=none

wifi_ipv6_ndp_stale_symptom_seen=no
wifi_ipv6_ndp_recurrence_captured=not_applicable

unexpected_reboot_or_hang_seen=no
display_corruption_or_black_screen_seen=no
abnormal_heat_seen=no
overall_result=pending
blocking_issue=none
notes=
EOF

  cat >"${artifact_dir}/collect_logo_visual_discrepancy_prewake.sh" <<'SCRIPT'
#!/usr/bin/env bash
set -euo pipefail

serial="${TB321FU_SERIAL:-__SERIAL__}"
script_dir="$(cd "$(dirname "$0")" && pwd)"
out_dir="${1:-${script_dir}/logo_visual_discrepancy_prewake}"

mkdir -p "${out_dir}"
date -Is >"${out_dir}/host_date.txt"
adb -s "${serial}" get-state >"${out_dir}/host_adb_state.txt" 2>&1 || true
adb -s "${serial}" shell '
date
echo shell_id=$(id)
echo uid=$(id -u)
echo ro_boot_serialno=$(getprop ro.boot.serialno)
echo ro_product_model=$(getprop ro.product.model)
echo ro_product_device=$(getprop ro.product.device)
echo slot=$(getprop ro.boot.slot_suffix)
echo boot_completed=$(getprop sys.boot_completed)
echo bootanim=$(getprop init.svc.bootanim)
' >"${out_dir}/device_state.txt" 2>&1 || true
adb -s "${serial}" shell 'dumpsys power 2>/dev/null | grep -E "mWakefulness=|mInteractive=|Display Power|mScreenState=|mHoldingDisplaySuspendBlocker" | head -160' \
  >"${out_dir}/power_display_focus.txt" 2>&1 || true
adb -s "${serial}" shell 'dumpsys display 2>/dev/null | grep -Ei "DisplayDeviceInfo|state=|state OFF|committedState|mScreenState|Display Power|mInteractive|brightness|mBrightness" | head -240' \
  >"${out_dir}/display_focus.txt" 2>&1 || true
adb -s "${serial}" shell 'dumpsys window 2>/dev/null | grep -E "mCurrentFocus=|mFocusedApp=|ResumedActivity|mShowingDream=|mDreamingLockscreen=" | head -120' \
  >"${out_dir}/top_activity_window.txt" 2>&1 || true
adb -s "${serial}" shell 'dumpsys SurfaceFlinger --list 2>/dev/null' \
  >"${out_dir}/surfaceflinger_layers.txt" 2>&1 || true
adb -s "${serial}" shell 'logcat -d -v threadtime -b main,system,crash -t 1200 2>/dev/null | grep -Ei "BootAnimation|SurfaceFlinger|DisplayPower|WindowManager|PowerManager|SDM|HWC|composer|drm|panel|fatal|timeout|hang|ANR" | tail -400' \
  >"${out_dir}/logcat_display_tail.txt" 2>&1 || true

{
  echo "classification=logo_visual_discrepancy_prewake_snapshot"
  echo "artifact_dir=${out_dir}"
  echo "serial=${serial}"
  printf "host_adb_state=%s\n" "$(sed -n '1p' "${out_dir}/host_adb_state.txt")"
  printf "boot_completed=%s\n" "$(sed -n 's/^boot_completed=//p' "${out_dir}/device_state.txt" | head -1)"
  printf "bootanim=%s\n" "$(sed -n 's/^bootanim=//p' "${out_dir}/device_state.txt" | head -1)"
  printf "wakefulness_asleep_or_doze_rows=%s\n" "$(grep -Ec 'mWakefulness=Asleep|mWakefulness=Dozing|mInteractive=false' "${out_dir}/power_display_focus.txt" 2>/dev/null || true)"
  printf "display_off_rows=%s\n" "$(grep -Eic 'state OFF|committedState OFF|mScreenState=OFF' "${out_dir}/display_focus.txt" 2>/dev/null || true)"
  printf "bootanimation_layer_count=%s\n" "$(grep -Ec 'BootAnimation' "${out_dir}/surfaceflinger_layers.txt" 2>/dev/null || true)"
} >"${out_dir}/summary.env"
SCRIPT
  sed -i "s/__SERIAL__/${serial}/g" "${artifact_dir}/collect_logo_visual_discrepancy_prewake.sh"
  chmod 0755 "${artifact_dir}/collect_logo_visual_discrepancy_prewake.sh"

  cat >"${artifact_dir}/collect_logo_visual_discrepancy_after_wake.sh" <<'SCRIPT'
#!/usr/bin/env bash
set -euo pipefail

serial="${TB321FU_SERIAL:-__SERIAL__}"
script_dir="$(cd "$(dirname "$0")" && pwd)"
out_dir="${1:-${script_dir}/logo_visual_discrepancy_after_wake}"

mkdir -p "${out_dir}"
date -Is >"${out_dir}/host_date.txt"
adb -s "${serial}" get-state >"${out_dir}/host_adb_state.txt" 2>&1 || true
adb -s "${serial}" shell '
date
echo shell_id=$(id)
echo uid=$(id -u)
echo ro_boot_serialno=$(getprop ro.boot.serialno)
echo ro_product_model=$(getprop ro.product.model)
echo ro_product_device=$(getprop ro.product.device)
echo slot=$(getprop ro.boot.slot_suffix)
echo boot_completed=$(getprop sys.boot_completed)
echo bootanim=$(getprop init.svc.bootanim)
' >"${out_dir}/device_state.txt" 2>&1 || true
adb -s "${serial}" shell 'dumpsys power 2>/dev/null | grep -E "mWakefulness=|mInteractive=|Display Power|mScreenState=|mHoldingDisplaySuspendBlocker" | head -160' \
  >"${out_dir}/power_display_focus.txt" 2>&1 || true
adb -s "${serial}" shell 'dumpsys display 2>/dev/null | grep -Ei "DisplayDeviceInfo|state=|state ON|committedState|mScreenState|Display Power|mInteractive|brightness|mBrightness" | head -240' \
  >"${out_dir}/display_focus.txt" 2>&1 || true
adb -s "${serial}" shell 'dumpsys window 2>/dev/null | grep -E "mCurrentFocus=|mFocusedApp=|ResumedActivity|mShowingDream=|mDreamingLockscreen=" | head -120' \
  >"${out_dir}/top_activity_window.txt" 2>&1 || true
adb -s "${serial}" shell 'dumpsys SurfaceFlinger --list 2>/dev/null' \
  >"${out_dir}/surfaceflinger_layers.txt" 2>&1 || true
adb -s "${serial}" shell 'logcat -d -v threadtime -b main,system,crash -t 1200 2>/dev/null | grep -Ei "BootAnimation|SurfaceFlinger|DisplayPower|WindowManager|PowerManager|SDM|HWC|composer|drm|panel|fatal|timeout|hang|ANR" | tail -400' \
  >"${out_dir}/logcat_display_tail.txt" 2>&1 || true

{
  echo "classification=logo_visual_discrepancy_after_wake_snapshot"
  echo "artifact_dir=${out_dir}"
  echo "serial=${serial}"
  printf "host_adb_state=%s\n" "$(sed -n '1p' "${out_dir}/host_adb_state.txt")"
  printf "boot_completed=%s\n" "$(sed -n 's/^boot_completed=//p' "${out_dir}/device_state.txt" | head -1)"
  printf "bootanim=%s\n" "$(sed -n 's/^bootanim=//p' "${out_dir}/device_state.txt" | head -1)"
  printf "wakefulness_or_interactive_rows=%s\n" "$(grep -Ec 'mWakefulness=Awake|mInteractive=true' "${out_dir}/power_display_focus.txt" 2>/dev/null || true)"
  printf "display_on_rows=%s\n" "$(grep -Eic 'state ON|committedState ON|mScreenState=ON' "${out_dir}/display_focus.txt" 2>/dev/null || true)"
  printf "bootanimation_layer_count=%s\n" "$(grep -Ec 'BootAnimation' "${out_dir}/surfaceflinger_layers.txt" 2>/dev/null || true)"
} >"${out_dir}/summary.env"
SCRIPT
  sed -i "s/__SERIAL__/${serial}/g" "${artifact_dir}/collect_logo_visual_discrepancy_after_wake.sh"
  chmod 0755 "${artifact_dir}/collect_logo_visual_discrepancy_after_wake.sh"

  cat >"${artifact_dir}/run_physical_gate_commands.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

cd /mnt/ssd2/lineage-23-TB321FU
serial="${serial}"
artifact_dir="${artifact_dir}"

echo "1. Fill \${artifact_dir}/visual_timestamps.env from human/video timing."
echo "2. Fill \${artifact_dir}/human_observation.env while executing the physical gates."
echo "3. Run the commands below in order. Stop on a real regression."
echo "If Lenovo-logo visual discrepancy occurs, first run:"
echo "  \${artifact_dir}/collect_logo_visual_discrepancy_prewake.sh"
echo "Then wake with the power button and run:"
echo "  \${artifact_dir}/collect_logo_visual_discrepancy_after_wake.sh"

device/lenovo/kirby/tools/tb321fu_boot_latency_audit.sh \\
  --serial "\${serial}" \\
  --adb-root \\
  --visual-timestamps "\${artifact_dir}/visual_timestamps.env" \\
  --output-dir "\${artifact_dir}/perf001_boot_latency_with_visual"

python3 device/lenovo/kirby/tools/tb321fu_human_gate_collect.py \\
  --serial "\${serial}" \\
  --artifact-dir "\${artifact_dir}/human_gate_before_camera_port1" \\
  --gate core --gate folio --gate usb --gate thermal

device/lenovo/kirby/tools/tb321fu_camera_matrix_lane.sh rear-still \\
  --serial "\${serial}" \\
  --artifact-dir "\${artifact_dir}/camera_rear_still" \\
  --window-seconds 30 \\
  --file-wait-seconds 20

device/lenovo/kirby/tools/tb321fu_camera_matrix_lane.sh video \\
  --serial "\${serial}" \\
  --artifact-dir "\${artifact_dir}/camera_short_video" \\
  --window-seconds 45 \\
  --file-wait-seconds 30

device/lenovo/kirby/tools/tb321fu_usb_port1_runtime_trace.sh \\
  --serial "\${serial}" \\
  --adb-root \\
  --watch-seconds 30 \\
  --output-dir "\${artifact_dir}/usb_port1_runtime_trace"

device/lenovo/kirby/tools/tb321fu_source_gki_component_sanity.sh \\
  --serial "\${serial}" \\
  --artifact-dir "\${artifact_dir}/source_gki_component_sanity_after_physical"

python3 device/lenovo/kirby/tools/tb321fu_component_validation_gatecheck.py \\
  --artifact-root "\${artifact_dir}/empty_gatecheck_root" \\
  --artifact-dir "\${artifact_dir}/source_gki_component_sanity_after_physical" \\
  --output "\${artifact_dir}/component_gatecheck_after_physical.txt" || true

python3 device/lenovo/kirby/tools/tb321fu_human_gate_collect.py \\
  --serial "\${serial}" \\
  --artifact-dir "\${artifact_dir}/human_gate_after_camera_port1" \\
  --gate core --gate folio --gate usb --gate thermal

device/lenovo/kirby/tools/tb321fu_m9438_physical_runtime_gate_package.sh \\
  --check \\
  --serial "\${serial}" \\
  --artifact-dir "\${artifact_dir}"
EOF
  chmod 0755 "${artifact_dir}/run_physical_gate_commands.sh"

  cat >"${artifact_dir}/README.md" <<EOF
# M9.456 remaining physical runtime gate package

This package covers only the gates still pending after M9.437:

- UI-001 Glimpse portrait/landscape and three-button navigation.
- PERF-001 visual Lenovo-logo, bootanimation, and lockscreen timestamps.
- M9.451 Lenovo-logo visual discrepancy pre-wake and post-wake snapshots.
- DMESG-003 physical credential lock/unlock cycle.
- DMESG-004 physical touch, folio, Wi-Fi, and component behavior.
- DMESG-005 camera still/video smoke.
- USB-PORT1 physical attach trace.
- Final read-only machine snapshot after camera, Port1, and component checks.
- WIFI-IPV6-NDP recurrence capture only if the stale-GUA symptom appears.

Run:

\`\`\`bash
\${artifact_dir}/run_physical_gate_commands.sh
\`\`\`

Then fill:

- \`${artifact_dir}/visual_timestamps.env\`
- \`${artifact_dir}/human_observation.env\`
- If \`logo_visual_discrepancy_seen=yes\`, run
  \`${artifact_dir}/collect_logo_visual_discrepancy_prewake.sh\` before the
  power-button wake, then run
  \`${artifact_dir}/collect_logo_visual_discrepancy_after_wake.sh\` immediately
  after the power-button wake.

Finally rerun:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_m9438_physical_runtime_gate_package.sh \\
  --check --serial ${serial} --artifact-dir ${artifact_dir}
\`\`\`
EOF

  cat >"${artifact_dir}/summary.env" <<EOF
classification=m9456_physical_runtime_gate_package_prepared
artifact_dir=${artifact_dir}
serial=${serial}
host_start_iso=$(date -Is)
device_mutation=none
physical_operation_performed=none
reboot_flash_sideload=none
check_status=not_run
EOF

  printf '%s\n' "${artifact_dir}"
  cat "${artifact_dir}/summary.env"
}

check_package() {
  local failures=0
  local obs="${artifact_dir}/human_observation.env"
  local visual="${artifact_dir}/visual_timestamps.env"
  local human_gate="${artifact_dir}/human_gate_before_camera_port1"
  local human_gate_after="${artifact_dir}/human_gate_after_camera_port1"
  local perf="${artifact_dir}/perf001_boot_latency_with_visual/summary.env"
  local port1="${artifact_dir}/usb_port1_runtime_trace/summary.env"
  local sanity="${artifact_dir}/source_gki_component_sanity_after_physical/classification.txt"
  local gatecheck="${artifact_dir}/component_gatecheck_after_physical.txt"
  local rear_still="${artifact_dir}/camera_rear_still/summary.txt"
  local short_video="${artifact_dir}/camera_short_video/summary.txt"
  local logo_prewake="${artifact_dir}/logo_visual_discrepancy_prewake"
  local logo_after_wake="${artifact_dir}/logo_visual_discrepancy_after_wake"
  local summary="${artifact_dir}/m9456_physical_gate_check_summary.env"

  require_file() {
    local file="$1" label="$2"
    if [[ ! -s "${file}" ]]; then
      printf 'fail_%s=missing_or_empty:%s\n' "${label}" "${file}" >>"${summary}"
      failures=$((failures + 1))
      return 1
    fi
    return 0
  }

  require_yes_key() {
    local key="$1"
    local actual
    actual="$(value_from_file "${key}" "${obs}")"
    if ! is_yes "${actual}"; then
      printf 'fail_%s=expected_yes_or_pass_got:%s\n' "${key}" "${actual:-missing}" >>"${summary}"
      failures=$((failures + 1))
    fi
  }

  require_recorded_key() {
    local key="$1"
    local actual
    actual="$(value_from_file "${key}" "${obs}")"
    if ! is_recorded "${actual}"; then
      printf 'fail_%s=missing_or_pending\n' "${key}" >>"${summary}"
      failures=$((failures + 1))
    fi
  }

  require_exact_key() {
    local file="$1" key="$2" expected="$3" label="$4" actual
    actual="$(value_from_file "${key}" "${file}")"
    if [[ "${actual}" != "${expected}" ]]; then
      printf 'fail_%s=expected_%s_got:%s\n' "${label}" "${expected}" "${actual:-missing}" >>"${summary}"
      failures=$((failures + 1))
    fi
  }

  require_count_ge_key() {
    local file="$1" key="$2" expected="$3" label="$4" actual
    actual="$(value_from_file "${key}" "${file}")"
    if ! int_ge "${actual}" "${expected}"; then
      printf 'fail_%s=expected_ge_%s_got:%s\n' "${label}" "${expected}" "${actual:-missing}" >>"${summary}"
      failures=$((failures + 1))
    fi
  }

  require_num_ge_key() {
    local file="$1" key="$2" expected="$3" label="$4" actual
    actual="$(value_from_file "${key}" "${file}")"
    if ! is_epoch "${actual}" || ! is_epoch "${expected}" || ! num_le "${expected}" "${actual}"; then
      printf 'fail_%s=expected_ge_%s_got:%s\n' "${label}" "${expected}" "${actual:-missing}" >>"${summary}"
      failures=$((failures + 1))
    fi
  }

  require_text_key_exact() {
    local file="$1" key="$2" expected="$3" label="$4" actual
    actual="$(value_from_file "${key}" "${file}")"
    if [[ "${actual}" != "${expected}" ]]; then
      printf 'fail_%s=expected_%s_got:%s\n' "${label}" "${expected}" "${actual:-missing}" >>"${summary}"
      failures=$((failures + 1))
    fi
  }

  require_grep() {
    local file="$1" pattern="$2" label="$3"
    if ! grep -Eq "${pattern}" "${file}" 2>/dev/null; then
      printf 'fail_%s=missing_pattern:%s\n' "${label}" "${pattern}" >>"${summary}"
      failures=$((failures + 1))
    fi
  }

  require_absent_grep() {
    local file="$1" pattern="$2" label="$3"
    if grep -Eq "${pattern}" "${file}" 2>/dev/null; then
      printf 'fail_%s=unexpected_pattern:%s\n' "${label}" "${pattern}" >>"${summary}"
      failures=$((failures + 1))
    fi
  }

  require_absent_file() {
    local file="$1" label="$2"
    if [[ -e "${file}" ]]; then
      printf 'fail_%s=unexpected_file:%s\n' "${label}" "${file}" >>"${summary}"
      failures=$((failures + 1))
    fi
  }

  require_uid_nonroot() {
    local file="$1" key="$2" label="$3" actual
    actual="$(value_from_file "${key}" "${file}")"
    if ! [[ "${actual}" =~ ^[0-9]+$ ]] || [[ "${actual}" == "0" ]]; then
      printf 'fail_%s=expected_nonroot_uid_got:%s\n' "${label}" "${actual:-missing}" >>"${summary}"
      failures=$((failures + 1))
    fi
  }

  require_markdown_count_exact() {
    local file="$1" key="$2" expected="$3" label="$4" actual
    actual="$(sed -nE "s/^- ${key}: \`([0-9]+)\`$/\\1/p" "${file}" 2>/dev/null | head -1)"
    if [[ "${actual}" != "${expected}" ]]; then
      printf 'fail_%s=expected_%s_got:%s\n' "${label}" "${expected}" "${actual:-missing}" >>"${summary}"
      failures=$((failures + 1))
    fi
  }

  require_markdown_count_ge() {
    local file="$1" key="$2" expected="$3" label="$4" actual
    actual="$(sed -nE "s/^- ${key}: \`([0-9]+)\`$/\\1/p" "${file}" 2>/dev/null | head -1)"
    if ! int_ge "${actual}" "${expected}"; then
      printf 'fail_%s=expected_ge_%s_got:%s\n' "${label}" "${expected}" "${actual:-missing}" >>"${summary}"
      failures=$((failures + 1))
    fi
  }

  markdown_value() {
    local file="$1" key="$2"
    sed -nE "s/^- ${key}: \`(.+)\`$/\\1/p" "${file}" 2>/dev/null | head -1
  }

  require_markdown_iso_key() {
    local file="$1" key="$2" label="$3" value
    value="$(markdown_value "${file}" "${key}")"
    require_iso_text "${value}" "${label}"
  }

  require_epoch_key() {
    local key="$1"
    local actual
    actual="$(value_from_file "${key}" "${obs}")"
    if ! is_epoch "${actual}"; then
      printf 'fail_%s=invalid_epoch:%s\n' "${key}" "${actual:-missing}" >>"${summary}"
      failures=$((failures + 1))
    fi
  }

  require_timestamp_order() {
    local file="$1" label="$2" logo bootanim lockscreen
    logo="$(value_from_file lenovo_logo_first_epoch "${file}")"
    bootanim="$(value_from_file bootanimation_first_epoch "${file}")"
    lockscreen="$(value_from_file lockscreen_first_epoch "${file}")"
    if is_epoch "${logo}" && is_epoch "${bootanim}" && is_epoch "${lockscreen}"; then
      if ! num_le "${logo}" "${bootanim}" || ! num_le "${bootanim}" "${lockscreen}"; then
        printf 'fail_%s_timestamp_order=expected_logo_le_bootanimation_le_lockscreen_got:%s,%s,%s\n' \
          "${label}" "${logo}" "${bootanim}" "${lockscreen}" >>"${summary}"
        failures=$((failures + 1))
      fi
    fi
  }

  check_logo_prewake_artifact() {
    local gate_dir="$1"
    require_file "${gate_dir}/summary.env" logo_prewake_summary >/dev/null || true
    require_file "${gate_dir}/host_date.txt" logo_prewake_host_date >/dev/null || true
    require_file "${gate_dir}/host_adb_state.txt" logo_prewake_host_adb_state >/dev/null || true
    require_file "${gate_dir}/device_state.txt" logo_prewake_device_state >/dev/null || true
    require_file "${gate_dir}/power_display_focus.txt" logo_prewake_power_display_focus >/dev/null || true
    require_file "${gate_dir}/display_focus.txt" logo_prewake_display_focus >/dev/null || true
    require_file "${gate_dir}/top_activity_window.txt" logo_prewake_top_activity_window >/dev/null || true
    require_file "${gate_dir}/surfaceflinger_layers.txt" logo_prewake_surfaceflinger_layers >/dev/null || true
    require_absent_file "${gate_dir}/error.txt" logo_prewake_error

    if [[ -s "${gate_dir}/host_adb_state.txt" ]]; then
      require_grep "${gate_dir}/host_adb_state.txt" '^device$' logo_prewake_adb_state
    fi
    if [[ -s "${gate_dir}/device_state.txt" ]]; then
      require_exact_key "${gate_dir}/device_state.txt" slot _a logo_prewake_slot
      require_exact_key "${gate_dir}/device_state.txt" boot_completed 1 logo_prewake_boot_completed
      require_exact_key "${gate_dir}/device_state.txt" bootanim stopped logo_prewake_bootanim_stopped
      require_uid_nonroot "${gate_dir}/device_state.txt" uid logo_prewake_uid
    fi
    if [[ -s "${gate_dir}/power_display_focus.txt" ]]; then
      require_grep "${gate_dir}/power_display_focus.txt" 'mWakefulness=Asleep|mWakefulness=Dozing|mInteractive=false' logo_prewake_power_not_awake
    fi
    if [[ -s "${gate_dir}/display_focus.txt" ]]; then
      require_grep "${gate_dir}/display_focus.txt" 'state OFF|committedState OFF|mScreenState=OFF' logo_prewake_display_off
    fi
    if [[ -s "${gate_dir}/surfaceflinger_layers.txt" ]]; then
      require_absent_grep "${gate_dir}/surfaceflinger_layers.txt" 'BootAnimation' logo_prewake_no_bootanimation_layer
      require_grep "${gate_dir}/surfaceflinger_layers.txt" 'StatusBar|NotificationShade|Launcher|launcher3|Keyguard' logo_prewake_systemui_layer
    fi
    if [[ -s "${gate_dir}/top_activity_window.txt" ]]; then
      require_grep "${gate_dir}/top_activity_window.txt" 'mCurrentFocus=Window|mFocusedApp=ActivityRecord|ResumedActivity' logo_prewake_focus
    fi
  }

  check_logo_after_wake_artifact() {
    local gate_dir="$1"
    require_file "${gate_dir}/summary.env" logo_after_wake_summary >/dev/null || true
    require_file "${gate_dir}/host_date.txt" logo_after_wake_host_date >/dev/null || true
    require_file "${gate_dir}/host_adb_state.txt" logo_after_wake_host_adb_state >/dev/null || true
    require_file "${gate_dir}/device_state.txt" logo_after_wake_device_state >/dev/null || true
    require_file "${gate_dir}/power_display_focus.txt" logo_after_wake_power_display_focus >/dev/null || true
    require_file "${gate_dir}/display_focus.txt" logo_after_wake_display_focus >/dev/null || true
    require_file "${gate_dir}/top_activity_window.txt" logo_after_wake_top_activity_window >/dev/null || true
    require_file "${gate_dir}/surfaceflinger_layers.txt" logo_after_wake_surfaceflinger_layers >/dev/null || true
    require_absent_file "${gate_dir}/error.txt" logo_after_wake_error

    if [[ -s "${gate_dir}/host_adb_state.txt" ]]; then
      require_grep "${gate_dir}/host_adb_state.txt" '^device$' logo_after_wake_adb_state
    fi
    if [[ -s "${gate_dir}/device_state.txt" ]]; then
      require_exact_key "${gate_dir}/device_state.txt" slot _a logo_after_wake_slot
      require_exact_key "${gate_dir}/device_state.txt" boot_completed 1 logo_after_wake_boot_completed
      require_exact_key "${gate_dir}/device_state.txt" bootanim stopped logo_after_wake_bootanim_stopped
      require_uid_nonroot "${gate_dir}/device_state.txt" uid logo_after_wake_uid
    fi
    if [[ -s "${gate_dir}/power_display_focus.txt" ]]; then
      require_grep "${gate_dir}/power_display_focus.txt" 'mWakefulness=Awake|mInteractive=true' logo_after_wake_power_awake
    fi
    if [[ -s "${gate_dir}/display_focus.txt" ]]; then
      require_grep "${gate_dir}/display_focus.txt" 'state ON|committedState ON|mScreenState=ON' logo_after_wake_display_on
    fi
    if [[ -s "${gate_dir}/surfaceflinger_layers.txt" ]]; then
      require_absent_grep "${gate_dir}/surfaceflinger_layers.txt" 'BootAnimation' logo_after_wake_no_bootanimation_layer
      require_grep "${gate_dir}/surfaceflinger_layers.txt" 'StatusBar|NotificationShade|Launcher|launcher3|Keyguard' logo_after_wake_systemui_layer
    fi
    if [[ -s "${gate_dir}/top_activity_window.txt" ]]; then
      require_grep "${gate_dir}/top_activity_window.txt" 'mCurrentFocus=Window|mFocusedApp=ActivityRecord|ResumedActivity' logo_after_wake_focus
    fi
  }

  first_line() {
    sed -n '1{s/\r$//;p;q;}' "$1" 2>/dev/null || true
  }

  iso_epoch() {
    python3 - "$1" <<'PY'
import datetime as dt
import sys

value = sys.argv[1].strip()
if value.endswith("Z"):
    value = value[:-1] + "+00:00"
parsed = dt.datetime.fromisoformat(value)
if parsed.tzinfo is None:
    raise ValueError("timezone missing")
print(f"{parsed.timestamp():.6f}")
PY
  }

  require_iso_text() {
    local value="$1" label="$2"
    if [[ -z "${value}" ]] || ! iso_epoch "${value}" >/dev/null 2>&1; then
      printf 'fail_%s=invalid_iso:%s\n' "${label}" "${value:-missing}" >>"${summary}"
      failures=$((failures + 1))
    fi
  }

  require_iso_file() {
    local file="$1" label="$2" value
    value="$(first_line "${file}")"
    require_iso_text "${value}" "${label}"
  }

  require_iso_key() {
    local file="$1" key="$2" label="$3" value
    value="$(value_from_file "${key}" "${file}")"
    require_iso_text "${value}" "${label}"
  }

  require_iso_order_values() {
    local earlier="$1" later="$2" label="$3"
    if [[ -z "${earlier}" || -z "${later}" ]]; then
      printf 'fail_%s=missing_iso_order_value:%s,%s\n' "${label}" "${earlier:-missing}" "${later:-missing}" >>"${summary}"
      failures=$((failures + 1))
      return
    fi
    if ! python3 - "$earlier" "$later" <<'PY' >/dev/null 2>&1
import datetime as dt
import sys

def parse(value: str) -> float:
    value = value.strip()
    if value.endswith("Z"):
        value = value[:-1] + "+00:00"
    parsed = dt.datetime.fromisoformat(value)
    if parsed.tzinfo is None:
        raise ValueError("timezone missing")
    return parsed.timestamp()

left = parse(sys.argv[1])
right = parse(sys.argv[2])
if right < left:
    raise SystemExit(1)
PY
    then
      printf 'fail_%s=expected_later_ge_earlier_got:%s,%s\n' "${label}" "${earlier}" "${later}" >>"${summary}"
      failures=$((failures + 1))
    fi
  }

  require_iso_order_files() {
    local earlier_file="$1" later_file="$2" label="$3"
    require_iso_order_values "$(first_line "${earlier_file}")" "$(first_line "${later_file}")" "${label}"
  }

  check_human_gate_artifact() {
    local gate_dir="$1" label="$2"
    if [[ -s "${gate_dir}/summary.txt" ]]; then
      require_text_key_exact "${gate_dir}/summary.txt" gates "core folio thermal usb" "${label}_gates"
    fi

    if [[ -s "${gate_dir}/host_date.txt" ]]; then
      require_iso_file "${gate_dir}/host_date.txt" "${label}_host_date"
    fi

    if [[ -s "${gate_dir}/device_state.txt" ]]; then
      require_text_key_exact "${gate_dir}/device_state.txt" ro_boot_serialno "${serial}" "${label}_serial"
      require_text_key_exact "${gate_dir}/device_state.txt" ro_product_model TB321FU "${label}_model"
      require_text_key_exact "${gate_dir}/device_state.txt" ro_product_device kirby "${label}_product_device"
      require_text_key_exact "${gate_dir}/device_state.txt" slot _a "${label}_slot"
      require_text_key_exact "${gate_dir}/device_state.txt" boot_completed 1 "${label}_boot_completed"
      require_text_key_exact "${gate_dir}/device_state.txt" wifi_on 1 "${label}_wifi_on"
    fi

    if [[ -s "${gate_dir}/host_adb_devices.txt" ]]; then
      require_grep "${gate_dir}/host_adb_devices.txt" "^${serial}[[:space:]]+device\\b" "${label}_adb_device"
    fi

    if [[ -s "${gate_dir}/top_activity_window.txt" ]]; then
      require_grep "${gate_dir}/top_activity_window.txt" '^  ResumedActivity: ActivityRecord' "${label}_resumed_activity"
      require_grep "${gate_dir}/top_activity_window.txt" '^  mCurrentFocus=Window' "${label}_current_focus"
      require_grep "${gate_dir}/top_activity_window.txt" '^  mFocusedApp=ActivityRecord' "${label}_focused_app"
    fi

    if [[ -s "${gate_dir}/thermal_top.txt" ]]; then
      require_grep "${gate_dir}/thermal_top.txt" '^Thermal Status: 0$' "${label}_thermal_status_normal"
      require_grep "${gate_dir}/thermal_top.txt" 'HAL Ready: true' "${label}_thermal_hal_ready"
    fi

    if [[ -s "${gate_dir}/input_folio.txt" ]]; then
      require_grep "${gate_dir}/input_folio.txt" 'TB321FU Folio Lid' "${label}_folio_lid_path"
      require_grep "${gate_dir}/input_folio.txt" 'NVTCapacitiveTouchScreen' "${label}_touch_path"
    fi

    if [[ -s "${gate_dir}/usb_state.txt" ]]; then
      require_grep "${gate_dir}/usb_state.txt" 'USB MANAGER STATE' "${label}_usb_manager_state"
      require_grep "${gate_dir}/usb_state.txt" 'port_manager=' "${label}_usb_port_manager"
    fi
  }

  : >"${summary}"
  {
    echo "classification=m9456_physical_runtime_gate_check"
    echo "artifact_dir=${artifact_dir}"
    echo "serial=${serial}"
  } >>"${summary}"

  require_file "${obs}" human_observation >/dev/null || true
  require_file "${visual}" visual_timestamps >/dev/null || true
  require_file "${human_gate}/summary.txt" human_gate_summary >/dev/null || true
  require_file "${human_gate}/host_date.txt" human_gate_host_date >/dev/null || true
  require_file "${human_gate}/device_state.txt" human_gate_device_state >/dev/null || true
  require_file "${human_gate}/host_adb_devices.txt" human_gate_host_adb_devices >/dev/null || true
  require_file "${human_gate}/top_activity_window.txt" human_gate_top_activity_window >/dev/null || true
  require_file "${human_gate}/input_folio.txt" human_gate_input_folio >/dev/null || true
  require_file "${human_gate}/usb_state.txt" human_gate_usb_state >/dev/null || true
  require_file "${human_gate}/thermal_top.txt" human_gate_thermal_top >/dev/null || true
  require_absent_file "${human_gate}/error.txt" human_gate_error
  require_file "${human_gate_after}/summary.txt" human_gate_after_summary >/dev/null || true
  require_file "${human_gate_after}/host_date.txt" human_gate_after_host_date >/dev/null || true
  require_file "${human_gate_after}/device_state.txt" human_gate_after_device_state >/dev/null || true
  require_file "${human_gate_after}/host_adb_devices.txt" human_gate_after_host_adb_devices >/dev/null || true
  require_file "${human_gate_after}/top_activity_window.txt" human_gate_after_top_activity_window >/dev/null || true
  require_file "${human_gate_after}/input_folio.txt" human_gate_after_input_folio >/dev/null || true
  require_file "${human_gate_after}/usb_state.txt" human_gate_after_usb_state >/dev/null || true
  require_file "${human_gate_after}/thermal_top.txt" human_gate_after_thermal_top >/dev/null || true
  require_absent_file "${human_gate_after}/error.txt" human_gate_after_error
  require_file "${perf}" perf_summary >/dev/null || true
  require_file "${port1}" port1_summary >/dev/null || true
  require_file "${sanity}" component_sanity >/dev/null || true
  require_file "${gatecheck}" component_gatecheck >/dev/null || true
  require_file "${rear_still}" camera_rear_still_summary >/dev/null || true
  require_file "${short_video}" camera_short_video_summary >/dev/null || true

  if [[ -s "${obs}" ]]; then
    require_recorded_key observer
    require_recorded_key date_time
    require_exact_key "${obs}" active_slot _a human_active_slot
    require_exact_key "${obs}" safe_path_unchanged yes human_safe_path_unchanged
    for key in \
      ui_glimpse_portrait_visible \
      ui_glimpse_landscape_visible \
      ui_glimpse_three_button_nav_unobscured \
      ui_glimpse_back_or_nav_exit_ok \
      perf_visual_timestamps_recorded \
      dmesg003_credential_lock_unlock_cycle \
      dmesg003_unlock_returns_to_user0 \
      dmesg004_touch_physical \
      dmesg004_folio_close_open \
      dmesg004_wifi_user_visible \
      dmesg005_camera_still_photo \
      dmesg005_camera_short_video \
      dmesg005_new_media_visible \
      usb_port1_trace_completed; do
      require_yes_key "${key}"
    done
    actual="$(value_from_file usb_port1_result "${obs}")"
    if ! is_port1_result_closing "${actual}"; then
      printf 'fail_usb_port1_result=expected_closing_value_got:%s\n' "${actual:-missing}" >>"${summary}"
      failures=$((failures + 1))
    fi
    require_yes_key overall_result
    for key in lenovo_logo_first_epoch bootanimation_first_epoch lockscreen_first_epoch; do
      require_epoch_key "${key}"
    done
    require_timestamp_order "${obs}" human
    logo_discrepancy_seen="$(value_from_file logo_visual_discrepancy_seen "${obs}")"
    if is_yes "${logo_discrepancy_seen}"; then
      require_yes_key logo_visual_discrepancy_adb_booted_if_seen
      require_yes_key logo_visual_discrepancy_power_wake_ok_if_seen
      check_logo_prewake_artifact "${logo_prewake}"
      check_logo_after_wake_artifact "${logo_after_wake}"
      require_file "${artifact_dir}/summary.env" package_summary >/dev/null || true
      if [[ -s "${artifact_dir}/summary.env" && -s "${logo_prewake}/host_date.txt" ]]; then
        require_iso_key "${artifact_dir}/summary.env" host_start_iso package_host_start_iso
        require_iso_file "${logo_prewake}/host_date.txt" logo_prewake_host_date_iso
        require_iso_order_values \
          "$(value_from_file host_start_iso "${artifact_dir}/summary.env")" \
          "$(first_line "${logo_prewake}/host_date.txt")" \
          package_start_logo_prewake_order
      fi
      if [[ -s "${logo_after_wake}/host_date.txt" ]]; then
        require_iso_file "${logo_after_wake}/host_date.txt" logo_after_wake_host_date_iso
      fi
      if [[ -s "${logo_prewake}/host_date.txt" && -s "${logo_after_wake}/host_date.txt" ]]; then
        require_iso_order_values \
          "$(first_line "${logo_prewake}/host_date.txt")" \
          "$(first_line "${logo_after_wake}/host_date.txt")" \
          logo_prewake_after_wake_order
      fi
      if [[ -s "${logo_after_wake}/host_date.txt" && -s "${human_gate_after}/host_date.txt" ]]; then
        require_iso_order_values \
          "$(first_line "${logo_after_wake}/host_date.txt")" \
          "$(first_line "${human_gate_after}/host_date.txt")" \
          logo_after_wake_final_human_gate_order
      fi
      actual="$(value_from_file logo_visual_discrepancy_after_wake_still_logo "${obs}")"
      if ! is_no "${actual}"; then
        printf 'fail_logo_visual_discrepancy_after_wake_still_logo=expected_no_got:%s\n' "${actual:-missing}" >>"${summary}"
        failures=$((failures + 1))
      fi
    elif is_no "${logo_discrepancy_seen}"; then
      :
    else
      printf 'fail_logo_visual_discrepancy_seen=expected_yes_or_no_got:%s\n' "${logo_discrepancy_seen:-missing}" >>"${summary}"
      failures=$((failures + 1))
    fi
    for key in \
      unexpected_reboot_or_hang_seen \
      display_corruption_or_black_screen_seen \
      abnormal_heat_seen; do
      actual="$(value_from_file "${key}" "${obs}")"
      if [[ "${actual}" != "no" ]]; then
        printf 'fail_%s=expected_no_got:%s\n' "${key}" "${actual:-missing}" >>"${summary}"
        failures=$((failures + 1))
      fi
    done
    for key in \
      dmesg003_user_visible_error \
      dmesg004_cvp_cdsp_user_visible_regression \
      dmesg005_user_visible_error \
      usb_port1_user_visible_error \
      logo_visual_discrepancy_user_visible_error \
      blocking_issue; do
      actual="$(value_from_file "${key}" "${obs}")"
      if [[ "${actual}" != "none" ]]; then
        printf 'fail_%s=expected_none_got:%s\n' "${key}" "${actual:-missing}" >>"${summary}"
        failures=$((failures + 1))
      fi
    done
    stale_seen="$(value_from_file wifi_ipv6_ndp_stale_symptom_seen "${obs}")"
    stale_captured="$(value_from_file wifi_ipv6_ndp_recurrence_captured "${obs}")"
    if [[ "${stale_seen}" == "yes" ]] && ! is_yes "${stale_captured}"; then
      printf 'fail_wifi_ipv6_ndp_recurrence=stale_seen_without_capture\n' >>"${summary}"
      failures=$((failures + 1))
    fi
  fi

  if [[ -s "${visual}" ]]; then
    for key in lenovo_logo_first_epoch bootanimation_first_epoch lockscreen_first_epoch; do
      actual="$(value_from_file "${key}" "${visual}")"
      if ! is_epoch "${actual}"; then
        printf 'fail_visual_%s=invalid_epoch:%s\n' "${key}" "${actual:-missing}" >>"${summary}"
        failures=$((failures + 1))
      fi
      if [[ -s "${obs}" ]]; then
        obs_actual="$(value_from_file "${key}" "${obs}")"
        if [[ -n "${actual}" && -n "${obs_actual}" && "${actual}" != "${obs_actual}" ]]; then
          printf 'fail_visual_%s=human_mismatch_visual:%s_human:%s\n' "${key}" "${actual}" "${obs_actual}" >>"${summary}"
          failures=$((failures + 1))
        fi
      fi
    done
    require_timestamp_order "${visual}" visual
  fi

  if [[ -s "${perf}" ]]; then
    perf_class="$(value_from_file classification "${perf}")"
    perf_visual="$(value_from_file visual_timestamps "${perf}")"
    if [[ "${perf_class}" != "perf001_boot_latency_snapshot_collected" || "${perf_visual}" != "provided" ]]; then
      printf 'fail_perf_summary=classification:%s_visual:%s\n' "${perf_class:-missing}" "${perf_visual:-missing}" >>"${summary}"
      failures=$((failures + 1))
    fi
    require_exact_key "${perf}" root_action attempted perf_root_action
    require_exact_key "${perf}" runtime_boot_completed 1 perf_boot_completed
    require_exact_key "${perf}" runtime_bootanim stopped perf_bootanim_stopped
    require_exact_key "${perf}" dmesg_collection collected perf_dmesg_collection
    require_count_ge_key "${perf}" bootmark_count 1 perf_bootmark_count
    require_exact_key "${perf}" early_boot_marker_window present perf_early_boot_marker_window
    require_exact_key "${perf}" planned_physical_operations none perf_planned_physical_operations
    require_exact_key "${perf}" planned_reboot_operations none perf_planned_reboot_operations
    require_num_ge_key "${perf}" logo_to_bootanimation_visual_s 0 perf_logo_to_bootanimation_visual_s
    require_num_ge_key "${perf}" bootanimation_to_lockscreen_visual_s 0 perf_bootanimation_to_lockscreen_visual_s
  fi

  check_human_gate_artifact "${human_gate}" human_gate
  check_human_gate_artifact "${human_gate_after}" human_gate_after
  if [[ -s "${human_gate}/host_date.txt" && -s "${human_gate_after}/host_date.txt" ]]; then
    require_iso_order_files \
      "${human_gate}/host_date.txt" \
      "${human_gate_after}/host_date.txt" \
      human_gate_before_after_host_date_order
  fi

  if [[ -s "${port1}" ]]; then
    port1_class="$(value_from_file classification "${port1}")"
    port1_watch_seconds="$(value_from_file watch_seconds "${port1}")"
    port1_adb_root="$(value_from_file adb_root_requested "${port1}")"
    port1_initial_uid="$(value_from_file initial_uid "${port1}")"
    port1_restore_unroot="$(value_from_file restore_unroot_requested "${port1}")"
    port1_unroot_action="$(value_from_file unroot_action "${port1}")"
    port1_host_start_iso="$(value_from_file host_start_iso "${port1}")"
    port1_host_end_iso="$(value_from_file host_end_iso "${port1}")"
    if [[ "${port1_class}" != "usb_port1_runtime_trace_collected" ]]; then
      printf 'fail_port1_summary=classification:%s\n' "${port1_class:-missing}" >>"${summary}"
      failures=$((failures + 1))
    fi
    if ! int_ge "${port1_watch_seconds}" 1; then
      printf 'fail_port1_watch_seconds=expected_ge_1_got:%s\n' "${port1_watch_seconds:-missing}" >>"${summary}"
      failures=$((failures + 1))
    fi
    require_iso_text "${port1_host_start_iso}" port1_host_start_iso
    require_iso_text "${port1_host_end_iso}" port1_host_end_iso
    require_iso_order_values "${port1_host_start_iso}" "${port1_host_end_iso}" port1_host_start_end_order
    if [[ -s "${human_gate}/host_date.txt" ]]; then
      require_iso_order_values "$(first_line "${human_gate}/host_date.txt")" "${port1_host_start_iso}" human_gate_before_port1_start_order
    fi
    if [[ -s "${human_gate_after}/host_date.txt" ]]; then
      require_iso_order_values "${port1_host_start_iso}" "$(first_line "${human_gate_after}/host_date.txt")" port1_start_human_gate_after_order
    fi
    if [[ "${port1_adb_root}" != "1" ]]; then
      printf 'fail_port1_adb_root_requested=expected_1_got:%s\n' "${port1_adb_root:-missing}" >>"${summary}"
      failures=$((failures + 1))
    fi
    if [[ "${port1_restore_unroot}" != "1" ]]; then
      printf 'fail_port1_restore_unroot_requested=expected_1_got:%s\n' "${port1_restore_unroot:-missing}" >>"${summary}"
      failures=$((failures + 1))
    fi
    if [[ "${port1_initial_uid}" != "0" && "${port1_unroot_action}" != "attempted" ]]; then
      printf 'fail_port1_unroot_action=expected_attempted_got:%s\n' "${port1_unroot_action:-missing}" >>"${summary}"
      failures=$((failures + 1))
    fi
    if [[ "${port1_initial_uid}" != "0" ]]; then
      local port1_post_unroot="${artifact_dir}/usb_port1_runtime_trace/post_unroot_state.txt"
      if [[ ! -s "${port1_post_unroot}" ]]; then
        printf 'fail_port1_post_unroot_state=missing_or_empty:%s\n' "${port1_post_unroot}" >>"${summary}"
        failures=$((failures + 1))
      else
        require_uid_nonroot "${port1_post_unroot}" uid port1_post_unroot_uid
        require_exact_key "${port1_post_unroot}" boot_completed 1 port1_post_unroot_boot_completed
      fi
    fi
    for key in role_write_operation dmesg_clear_operation reboot_operation flash_operation sideload_operation; do
      actual="$(value_from_file "${key}" "${port1}")"
      if [[ "${actual}" != "none" ]]; then
        printf 'fail_port1_%s=expected_none_got:%s\n' "${key}" "${actual:-missing}" >>"${summary}"
        failures=$((failures + 1))
      fi
    done
  fi

  if [[ -s "${sanity}" ]]; then
    sanity_class="$(value_from_file classification "${sanity}")"
    sanity_failures="$(value_from_file failures "${sanity}")"
    sanity_pending="$(value_from_file pending "${sanity}")"
    if [[ "${sanity_class}" != "source_gki_component_core_pass" || "${sanity_failures}" != "0" || "${sanity_pending}" != "0" ]]; then
      printf 'fail_component_sanity=classification:%s_failures:%s_pending:%s\n' "${sanity_class:-missing}" "${sanity_failures:-missing}" "${sanity_pending:-missing}" >>"${summary}"
      failures=$((failures + 1))
    fi
    sanity_host_start_iso="$(value_from_file host_start_iso "${sanity}")"
    sanity_host_end_iso="$(value_from_file host_end_iso "${sanity}")"
    require_iso_text "${sanity_host_start_iso}" component_sanity_host_start_iso
    require_iso_text "${sanity_host_end_iso}" component_sanity_host_end_iso
    require_iso_order_values "${sanity_host_start_iso}" "${sanity_host_end_iso}" component_sanity_host_start_end_order
  fi

  if [[ -s "${gatecheck}" ]]; then
    gatecheck_generated_at="$(markdown_value "${gatecheck}" generated_at)"
    require_markdown_iso_key "${gatecheck}" generated_at component_gatecheck_generated_at
    require_markdown_count_ge "${gatecheck}" artifact_count 1 component_gatecheck_artifact_count
    require_markdown_count_exact "${gatecheck}" stop_count 0 component_gatecheck_stop_count
    require_markdown_count_exact "${gatecheck}" review_count 0 component_gatecheck_review_count
    require_markdown_count_ge "${gatecheck}" pass_candidate_count 1 component_gatecheck_pass_candidate_count
    if [[ -s "${sanity}" ]]; then
      require_iso_order_values \
        "$(value_from_file host_end_iso "${sanity}")" \
        "${gatecheck_generated_at}" \
        component_sanity_end_gatecheck_generated_order
    fi
    if [[ -s "${human_gate_after}/host_date.txt" ]]; then
      require_iso_order_values \
        "${gatecheck_generated_at}" \
        "$(first_line "${human_gate_after}/host_date.txt")" \
        component_gatecheck_generated_human_gate_after_order
    fi
  fi

  if [[ -s "${rear_still}" ]]; then
    require_exact_key "${rear_still}" scenario rear-still camera_rear_still_scenario
    require_exact_key "${rear_still}" result PASS_LIKELY camera_rear_still_result
    require_count_ge_key "${rear_still}" new_image_count 1 camera_rear_still_new_image
    require_exact_key "${rear_still}" strict_camera_crash_count 0 camera_rear_still_strict
    require_exact_key "${rear_still}" runtime_identity_continuity true camera_rear_still_identity
    require_exact_key "${rear_still}" camera_provider_pid_continuity true camera_rear_still_provider_pid
    require_exact_key "${rear_still}" cameraserver_pid_continuity true camera_rear_still_cameraserver_pid
    require_exact_key "${rear_still}" new_camera_runtime_error_count 0 camera_rear_still_runtime_errors
    require_iso_key "${rear_still}" host_start_iso camera_rear_still_host_start_iso
    require_iso_key "${rear_still}" host_end_iso camera_rear_still_host_end_iso
    require_iso_order_values \
      "$(value_from_file host_start_iso "${rear_still}")" \
      "$(value_from_file host_end_iso "${rear_still}")" \
      camera_rear_still_host_start_end_order
  fi

  if [[ -s "${short_video}" ]]; then
    require_exact_key "${short_video}" scenario video camera_short_video_scenario
    require_exact_key "${short_video}" result PASS_LIKELY camera_short_video_result
    require_count_ge_key "${short_video}" new_video_count 1 camera_short_video_new_video
    require_exact_key "${short_video}" strict_camera_crash_count 0 camera_short_video_strict
    require_exact_key "${short_video}" runtime_identity_continuity true camera_short_video_identity
    require_exact_key "${short_video}" camera_provider_pid_continuity true camera_short_video_provider_pid
    require_exact_key "${short_video}" cameraserver_pid_continuity true camera_short_video_cameraserver_pid
    require_exact_key "${short_video}" new_camera_runtime_error_count 0 camera_short_video_runtime_errors
    require_iso_key "${short_video}" host_start_iso camera_short_video_host_start_iso
    require_iso_key "${short_video}" host_end_iso camera_short_video_host_end_iso
    require_iso_order_values \
      "$(value_from_file host_start_iso "${short_video}")" \
      "$(value_from_file host_end_iso "${short_video}")" \
      camera_short_video_host_start_end_order
  fi

  if [[ -s "${human_gate}/host_date.txt" && -s "${rear_still}" ]]; then
    require_iso_order_values \
      "$(first_line "${human_gate}/host_date.txt")" \
      "$(value_from_file host_start_iso "${rear_still}")" \
      human_gate_before_camera_rear_start_order
  fi
  if [[ -s "${rear_still}" && -s "${short_video}" ]]; then
    require_iso_order_values \
      "$(value_from_file host_end_iso "${rear_still}")" \
      "$(value_from_file host_start_iso "${short_video}")" \
      camera_rear_end_short_video_start_order
  fi
  if [[ -s "${short_video}" && -s "${port1}" ]]; then
    require_iso_order_values \
      "$(value_from_file host_end_iso "${short_video}")" \
      "$(value_from_file host_start_iso "${port1}")" \
      camera_short_video_end_port1_start_order
  fi
  if [[ -s "${port1}" && -s "${sanity}" ]]; then
    require_iso_order_values \
      "$(value_from_file host_end_iso "${port1}")" \
      "$(value_from_file host_start_iso "${sanity}")" \
      port1_end_component_sanity_start_order
  fi
  if [[ -s "${sanity}" && -s "${human_gate_after}/host_date.txt" ]]; then
    require_iso_order_values \
      "$(value_from_file host_end_iso "${sanity}")" \
      "$(first_line "${human_gate_after}/host_date.txt")" \
      component_sanity_end_human_gate_after_order
  fi

  {
    echo "failure_count=${failures}"
    if (( failures == 0 )); then
      echo "result=pass"
      echo "queue_impact=all_remaining_physical_gates_pass_ready"
    else
      echo "result=fail"
      echo "queue_impact=physical_gates_not_closed"
    fi
  } >>"${summary}"

  cat "${summary}"
  (( failures == 0 ))
}

case "${mode}" in
  prepare) prepare_package ;;
  check) check_package ;;
  *)
    echo "ERROR: unsupported mode: ${mode}" >&2
    exit 2
    ;;
esac
