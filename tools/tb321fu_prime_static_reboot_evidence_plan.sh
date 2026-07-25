#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_static_reboot_evidence_plan.sh [options]

Options:
  --scenario NAME        plan | template | post-reboot-collect
                         default: plan
  --serial SERIAL        target serial. default: HA2C5K1V
  --artifact-dir DIR     output directory
  --adb-root-for-pstore  for post-reboot-collect only, restart adbd as root
                         before pstore/tombstone collection
  -h, --help             show this help

Default plan/template scenarios do not use adb, fastboot, launch apps, collect
logs, reboot, flash, build, wipe, or mutate device state.

The post-reboot-collect scenario is for after a human-observed Prime Video
static/noise display and unexpected reboot. It uses scoped adb only, does not
launch or stop Prime Video, does not reboot, does not flash, and does not write
userdata/metadata. With --adb-root-for-pstore it may restart adbd as root after
the protected-playback observation is already over; do not use root-enabled
playback evidence as a Prime pass.
USAGE
}

serial="HA2C5K1V"
scenario="plan"
artifact_dir="/mnt/ssd2/tb321fu_image_backups/prime_static_reboot_evidence_$(date +%Y%m%d_%H%M%S)"
adb_root_for_pstore=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --scenario)
      scenario="${2:?missing value for --scenario}"
      shift 2
      ;;
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --artifact-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    --adb-root-for-pstore)
      adb_root_for_pstore=1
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

case "${scenario}" in
  plan|template|post-reboot-collect)
    ;;
  *)
    echo "unknown scenario: ${scenario}" >&2
    usage >&2
    exit 2
    ;;
esac

mkdir -p "${artifact_dir}"

adb_cmd() {
  adb -s "${serial}" "$@"
}

adb_shell() {
  adb_cmd shell "$@" | tr -d '\r'
}

capture_host() {
  local name="$1"
  shift
  {
    printf '# %s\n' "${name}"
    printf '# %s\n\n' "$(date -Is)"
    "$@"
  } >"${artifact_dir}/${name}.txt" 2>&1 || true
}

capture_shell() {
  local name="$1"
  shift
  {
    printf '# %s\n' "${name}"
    printf '# %s\n\n' "$(date -Is)"
    adb_shell "$@" 2>&1 || true
  } >"${artifact_dir}/${name}.txt"
}

host_focus_filter() {
  local src="$1"
  local dst="$2"
  local pattern="$3"
  local context="${4:-8}"
  local tail_lines="${5:-800}"

  {
    printf '# %s\n' "$(basename "${dst}" .txt)"
    printf '# %s\n\n' "$(date -Is)"
    if command -v rg >/dev/null 2>&1; then
      rg -a -i -C "${context}" -e "${pattern}" "${src}" | tail -n "${tail_lines}" || true
    else
      grep -a -Ei -C "${context}" "${pattern}" "${src}" | tail -n "${tail_lines}" || true
    fi
  } >"${dst}" 2>&1 || true
}

write_template() {
  cat >"${artifact_dir}/human_prime_static_reboot_observation.env" <<'EOF'
# Fill this immediately after the human-observed Prime Video static/noise reboot.
# Keep exact observations. Do not convert this file into Prime pass evidence.

source_gki_baseline=M8.601
prime_visible_before_exit=pending
prime_audio_present_before_exit=pending
playback_mode_observed=pending
title_class_observed=pending
adb_root_state_during_playback=pending
prime_restarted_after_debug_state_change=pending
exit_navigation_method_observed=pending
exit_navigation_static_or_noise_seen=pending
exit_navigation_display_corruption_seen=pending
exit_navigation_black_screen_seen=pending
exit_navigation_hang_or_reboot_seen=pending
exit_navigation_abnormal_heat_seen=pending
device_rebooted=pending
reboot_reached_home_or_adb=pending
post_reboot_collection_artifact=pending
pstore_or_bootreason_collected=pending
human_notes=

# For the M8.824 failure class, expected failing values are similar to:
# prime_visible_before_exit=yes
# exit_navigation_method_observed=3button_back_or_equivalent
# exit_navigation_static_or_noise_seen=yes
# exit_navigation_display_corruption_seen=yes
# exit_navigation_hang_or_reboot_seen=yes
# device_rebooted=yes
EOF
}

write_plan() {
  cat >"${artifact_dir}/README.md" <<EOF
# Prime Video static/reboot evidence plan

This artifact is for the M8.824 Prime Video failure class: protected playback
can become visible, but return/back navigation can produce full-screen
static/noise and an unexpected reboot.

## Boundary

Default plan/template generation is offline only. It does not use adb,
fastboot, launch apps, collect logs, reboot, flash, build, wipe, or mutate
device state.

## Human sequence

1. Keep adb root disabled before protected Prime playback.
2. Start Prime Video playback and confirm whether video/audio are visible.
3. Exercise the return/back navigation path that previously produced static.
4. If the device reboots, wait for Android/ADB to return before changing app or
   debug state.
5. Run the post-reboot collector command below, preferably before launching
   more apps or reproducing other issues.

## Post-reboot collector command

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_prime_static_reboot_evidence_plan.sh \\
  --scenario post-reboot-collect \\
  --serial ${serial} \\
  --artifact-dir ${artifact_dir}/post_reboot_collect
\`\`\`

If pstore/tombstones are permission-denied and protected playback is already
over, the root-assisted variant can be used:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_prime_static_reboot_evidence_plan.sh \\
  --scenario post-reboot-collect \\
  --serial ${serial} \\
  --artifact-dir ${artifact_dir}/post_reboot_collect_root \\
  --adb-root-for-pstore
\`\`\`

Do not use a root-enabled playback window as Prime protected-playback pass
evidence. Root-assisted collection is only for after the reboot already
occurred.

## Offline triage command

After post-reboot collection, classify the artifact locally:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_prime_static_reboot_triage.sh \\
  --artifact-dir ${artifact_dir}/post_reboot_collect
\`\`\`

Then convert the triage summary into the next implementation branch:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_prime_static_reboot_branch_plan.sh \\
  --triage-summary ${artifact_dir}/post_reboot_collect/prime_static_reboot_triage/triage_summary.env
\`\`\`

Before editing source, run the source-edit preflight:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_prime_static_reboot_source_edit_preflight.sh \\
  --branch-plan ${artifact_dir}/post_reboot_collect/prime_static_reboot_triage/branch_plan/branch_plan.env
\`\`\`
EOF

  cat >"${artifact_dir}/post_reboot_collect_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
device/lenovo/kirby/tools/tb321fu_prime_static_reboot_evidence_plan.sh \\
  --scenario post-reboot-collect \\
  --serial ${serial} \\
  --artifact-dir ${artifact_dir}/post_reboot_collect
EOF
  chmod +x "${artifact_dir}/post_reboot_collect_command.sh"

  cat >"${artifact_dir}/triage_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
device/lenovo/kirby/tools/tb321fu_prime_static_reboot_triage.sh \\
  --artifact-dir ${artifact_dir}/post_reboot_collect
EOF
  chmod +x "${artifact_dir}/triage_command.sh"

  cat >"${artifact_dir}/branch_plan_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
device/lenovo/kirby/tools/tb321fu_prime_static_reboot_branch_plan.sh \\
  --triage-summary ${artifact_dir}/post_reboot_collect/prime_static_reboot_triage/triage_summary.env
EOF
  chmod +x "${artifact_dir}/branch_plan_command.sh"

  cat >"${artifact_dir}/source_edit_preflight_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
device/lenovo/kirby/tools/tb321fu_prime_static_reboot_source_edit_preflight.sh \\
  --branch-plan ${artifact_dir}/post_reboot_collect/prime_static_reboot_triage/branch_plan/branch_plan.env
EOF
  chmod +x "${artifact_dir}/source_edit_preflight_command.sh"
}

post_reboot_collect() {
  {
    printf 'artifact_dir=%s\n' "${artifact_dir}"
    printf 'serial=%s\n' "${serial}"
    printf 'scenario=post-reboot-collect\n'
    printf 'adb_root_for_pstore=%s\n' "${adb_root_for_pstore}"
    printf 'start_time=%s\n' "$(date -Is)"
    printf 'device_operation=scoped_adb_readonly_after_reboot'
    if [[ "${adb_root_for_pstore}" == "1" ]]; then
      printf '_plus_adbd_root_restart'
    fi
    printf '\n'
  } >"${artifact_dir}/collection_context.env"

  capture_host adb_state adb_cmd get-state

  if [[ "${adb_root_for_pstore}" == "1" ]]; then
    capture_host adb_root adb_cmd root
    capture_host adb_wait_after_root adb_cmd wait-for-device
  fi

  capture_shell boot_state '
printf "sys.boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "ro.boot.slot_suffix=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "ro.boot.verifiedbootstate=%s\n" "$(getprop ro.boot.verifiedbootstate)"
printf "service.adb.root=%s\n" "$(getprop service.adb.root)"
printf "ro.boot.bootreason=%s\n" "$(getprop ro.boot.bootreason)"
printf "sys.boot.reason=%s\n" "$(getprop sys.boot.reason)"
printf "persist.sys.boot.reason=%s\n" "$(getprop persist.sys.boot.reason)"
printf "ro.runtime.firstboot=%s\n" "$(getprop ro.runtime.firstboot)"
printf "boot_id=%s\n" "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
printf "uptime=%s\n" "$(cat /proc/uptime 2>/dev/null)"
printf "date=%s\n" "$(date -Is 2>/dev/null || date)"
'

  capture_shell last_boot_reasons '
getprop | grep -Ei "bootreason|boot.reason|reboot|panic|watchdog|thermal|shutdown|last" | sort
'

  capture_shell pstore_listing '
ls -la /sys/fs/pstore 2>&1 || true
find /sys/fs/pstore -maxdepth 1 -type f -printf "%f %s bytes\n" 2>&1 | sort || true
'

  capture_shell pstore_contents '
for f in /sys/fs/pstore/*; do
  [ -e "$f" ] || continue
  echo "===== $f ====="
  sed -n "1,240p" "$f" 2>&1 || true
done
'

  capture_shell dmesg_tail '
dmesg -T 2>/dev/null | tail -n 400 || dmesg 2>/dev/null | tail -n 400 || true
'

  capture_shell dropbox_full 'dumpsys dropbox --print 2>/dev/null || true'
  host_focus_filter \
    "${artifact_dir}/dropbox_full.txt" \
    "${artifact_dir}/dropbox_prime_reboot_focus.txt" \
    'system_server|watchdog|kernel|panic|reboot|crash|tombstone|surfaceflinger|composer|hwc|display|drm|widevine|oemcrypto|amazon|prime|avod' \
    8 \
    800

  capture_shell tombstone_anr_listing '
ls -la /data/tombstones /data/anr 2>&1 || true
for f in /data/tombstones/tombstone_* /data/anr/*; do
  [ -e "$f" ] || continue
  echo "===== $f ====="
  head -n 120 "$f" 2>&1 || true
done
'

  capture_shell surfaceflinger_after_reboot 'dumpsys SurfaceFlinger 2>&1 || true'
  capture_shell display_after_reboot 'dumpsys display 2>&1 || true'
  capture_shell activity_window_after_reboot '
dumpsys window 2>/dev/null | grep -E "mCurrentFocus|mFocusedApp|mTopFullscreenOpaqueWindowState" || true
dumpsys activity activities 2>/dev/null | grep -E "topResumedActivity|ResumedActivity|mResumedActivity" | head -n 80 || true
'

  adb_cmd logcat -d -v threadtime -b main,system,crash,kernel \
    >"${artifact_dir}/logcat_post_reboot_threadtime.txt" 2>&1 || true

  local bootreason sysreason pstore_entries tombstone_entries crash_lines
  bootreason="$(sed -n 's/^ro.boot.bootreason=//p' "${artifact_dir}/boot_state.txt" | tail -n 1)"
  sysreason="$(sed -n 's/^sys.boot.reason=//p' "${artifact_dir}/boot_state.txt" | tail -n 1)"
  pstore_entries="$(grep -Ec '^[^ ]+ [0-9]+ bytes$' "${artifact_dir}/pstore_listing.txt" 2>/dev/null || true)"
  tombstone_entries="$(grep -Ec '^===== /data/(tombstones|anr)/' "${artifact_dir}/tombstone_anr_listing.txt" 2>/dev/null || true)"
  crash_lines="$(grep -Eic 'fatal|crash|tombstone|watchdog|panic|surfaceflinger|composer|hwc|display|widevine|oemcrypto|amazon|avod' "${artifact_dir}/logcat_post_reboot_threadtime.txt" 2>/dev/null || true)"

  {
    printf 'timestamp=%s\n' "$(date -Is)"
    printf 'classification=prime_static_reboot_post_reboot_artifact_collected\n'
    printf 'artifact_dir=%s\n' "${artifact_dir}"
    printf 'serial=%s\n' "${serial}"
    printf 'adb_root_for_pstore=%s\n' "${adb_root_for_pstore}"
    printf 'ro_boot_bootreason=%s\n' "${bootreason:-missing}"
    printf 'sys_boot_reason=%s\n' "${sysreason:-missing}"
    printf 'pstore_entry_count=%s\n' "${pstore_entries}"
    printf 'tombstone_or_anr_entry_count=%s\n' "${tombstone_entries}"
    printf 'focused_crash_line_count=%s\n' "${crash_lines}"
    printf 'dropbox_filter_location=host\n'
    printf 'collector_device_side_focus_grep=0\n'
    printf 'device_operation=scoped_adb_post_reboot_collection\n'
    printf 'next_action=pair_this_with_human_prime_static_reboot_observation_env_and_triage_display_drm_composer_crash_class\n'
  } >"${artifact_dir}/summary.txt"

  cat "${artifact_dir}/summary.txt"
}

write_template

case "${scenario}" in
  plan)
    write_plan
    {
      printf 'timestamp=%s\n' "$(date -Is)"
      printf 'classification=prime_static_reboot_evidence_plan_written\n'
      printf 'artifact_dir=%s\n' "${artifact_dir}"
      printf 'serial=%s\n' "${serial}"
      printf 'device_operation=none\n'
      printf 'human_observation_template=%s\n' "${artifact_dir}/human_prime_static_reboot_observation.env"
      printf 'post_reboot_collect_command=%s\n' "${artifact_dir}/post_reboot_collect_command.sh"
      printf 'triage_command=%s\n' "${artifact_dir}/triage_command.sh"
      printf 'branch_plan_command=%s\n' "${artifact_dir}/branch_plan_command.sh"
      printf 'source_edit_preflight_command=%s\n' "${artifact_dir}/source_edit_preflight_command.sh"
    } | tee "${artifact_dir}/summary.txt"
    ;;
  template)
    {
      printf 'timestamp=%s\n' "$(date -Is)"
      printf 'classification=prime_static_reboot_human_template_written\n'
      printf 'artifact_dir=%s\n' "${artifact_dir}"
      printf 'serial=%s\n' "${serial}"
      printf 'device_operation=none\n'
      printf 'human_observation_template=%s\n' "${artifact_dir}/human_prime_static_reboot_observation.env"
    } | tee "${artifact_dir}/summary.txt"
    ;;
  post-reboot-collect)
    post_reboot_collect
    ;;
esac
