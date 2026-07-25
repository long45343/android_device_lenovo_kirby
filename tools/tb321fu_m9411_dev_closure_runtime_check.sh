#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: tb321fu_m9411_dev_closure_runtime_check.sh --output-dir DIR [options]

Options:
  --serial SERIAL       Target ADB serial (default: HA2C5K1V).
  --stable-seconds N    Continuity window (default: 60).
  --sample-seconds N    Sample interval (default: 5).
  --output-dir DIR      Host artifact directory (required).
  -h, --help            Show this help.

Read-only M9.411 post-GApps-sideload normalization gate. It never requests ADB root,
changes a setting, clears a log buffer, launches an app, reboots, flashes, or
writes device storage. It requires normal slot-A Android, the final non-root
shell/classpath stages, the real-data adbroot label, stable credstore/core/media
PIDs, correct Dolby store ownership, restored GApps packages, preserved setup
state, and an empty crash buffer.
EOF
}

serial="HA2C5K1V"
output_dir=""
stable_seconds=60
sample_seconds=5

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial) serial="$2"; shift 2 ;;
    --output-dir) output_dir="$2"; shift 2 ;;
    --stable-seconds) stable_seconds="$2"; shift 2 ;;
    --sample-seconds) sample_seconds="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ -z "$output_dir" ]]; then
  echo "--output-dir is required" >&2
  exit 2
fi
if [[ ! "$stable_seconds" =~ ^[1-9][0-9]*$ || ! "$sample_seconds" =~ ^[1-9][0-9]*$ ]]; then
  echo "--stable-seconds and --sample-seconds must be positive integers" >&2
  exit 2
fi

mkdir -p "$output_dir"
adb=(/usr/bin/adb -s "$serial")

device_value() {
  "${adb[@]}" shell "$1" 2>/dev/null | tr -d '\r'
}

write_transport_failure() {
  local state="$1"
  printf 'status=not_ready\nreason=adb_state_not_device\nadb_state=%s\nserial=%s\n' \
    "$state" "$serial" > "$output_dir/summary.env"
}

state="$("${adb[@]}" get-state 2>/dev/null || true)"
if [[ "$state" != "device" ]]; then
  write_transport_failure "$state"
  echo "M9.411 runtime check not ready: adb state is '$state'" >&2
  exit 10
fi

row_command='printf "%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s" "$(getprop sys.boot_completed)" "$(getprop ro.boot.slot_suffix)" "$(id -u)" "$(getprop sys.tb321fu.stage.post_mount_data_prep)" "$(getprop sys.tb321fu.stage.classpath_replay)" "$(getprop sys.tb321fu.stage.adbd_classpath_replay)" "$(pidof adbd)" "$(getprop init.svc.credstore)" "$(pidof credstore)" "${#BOOTCLASSPATH}" "${#DEX2OATBOOTCLASSPATH}" "$(cat /proc/sys/kernel/random/boot_id)" "$(pidof system_server)" "$(pidof surfaceflinger)" "$(pidof mediaserver)" "$(pidof vendor.dolby.media.c2@1.0-service)" "$(pidof vendor.dolby.media.c2@1.0-service-vision)"'

header='elapsed_s|boot_completed|slot|uid|post_mount|classpath|adbd_replay|adbd_pid|credstore_state|credstore_pid|bootclasspath_len|dex2oatbootclasspath_len|boot_id|system_server_pid|surfaceflinger_pid|mediaserver_pid|dolby_normal_pid|dolby_vision_pid'
printf '%s\n' "$header" > "$output_dir/continuity.psv"

baseline="$(device_value "$row_command" || true)"
if [[ -z "$baseline" ]]; then
  printf 'status=fail\nreason=empty_initial_runtime_row\n' > "$output_dir/summary.env"
  exit 11
fi
printf '0|%s\n' "$baseline" >> "$output_dir/continuity.psv"

field() {
  local row="$1"
  local number="$2"
  printf '%s\n' "$row" | cut -d '|' -f "$number"
}

baseline_boot="$(field "$baseline" 1)"
baseline_slot="$(field "$baseline" 2)"
baseline_uid="$(field "$baseline" 3)"
baseline_post_mount="$(field "$baseline" 4)"
baseline_classpath="$(field "$baseline" 5)"
baseline_replay="$(field "$baseline" 6)"
baseline_adbd="$(field "$baseline" 7)"
baseline_credstore_state="$(field "$baseline" 8)"
baseline_credstore="$(field "$baseline" 9)"
baseline_bcp="$(field "$baseline" 10)"
baseline_d2oat="$(field "$baseline" 11)"
baseline_boot_id="$(field "$baseline" 12)"
baseline_system_server="$(field "$baseline" 13)"
baseline_surfaceflinger="$(field "$baseline" 14)"
baseline_mediaserver="$(field "$baseline" 15)"
baseline_dolby_normal="$(field "$baseline" 16)"
baseline_dolby_vision="$(field "$baseline" 17)"

failures=()
require_equal() {
  local name="$1"
  local actual="$2"
  local expected="$3"
  if [[ "$actual" != "$expected" ]]; then
    failures+=("${name}_expected_${expected}_actual_${actual:-missing}")
  fi
}
require_nonempty() {
  local name="$1"
  local actual="$2"
  if [[ -z "$actual" ]]; then
    failures+=("${name}_missing")
  fi
}

require_equal boot_completed "$baseline_boot" 1
require_equal slot "$baseline_slot" _a
require_equal uid "$baseline_uid" 2000
require_equal post_mount "$baseline_post_mount" done
require_equal classpath "$baseline_classpath" done
require_equal adbd_replay "$baseline_replay" done
require_equal credstore_state "$baseline_credstore_state" running
require_equal bootclasspath_len "$baseline_bcp" 2540
require_equal dex2oatbootclasspath_len "$baseline_d2oat" 574
require_nonempty adbd_pid "$baseline_adbd"
require_nonempty credstore_pid "$baseline_credstore"
require_nonempty boot_id "$baseline_boot_id"
require_nonempty system_server_pid "$baseline_system_server"
require_nonempty surfaceflinger_pid "$baseline_surfaceflinger"
require_nonempty mediaserver_pid "$baseline_mediaserver"
require_nonempty dolby_normal_pid "$baseline_dolby_normal"
require_nonempty dolby_vision_pid "$baseline_dolby_vision"

"${adb[@]}" shell ls -Zd /data/adbroot > "$output_dir/adbroot_ls_Zd.txt" 2>&1 || true
adbroot_verification="direct_stat"
if ! rg -q '^drwx------ .*root +root +u:object_r:adbroot_data_file:s0 .* /data/adbroot$' \
    "$output_dir/adbroot_ls_Zd.txt"; then
  adbroot_verification="nonroot_selinux_attestation"
  timeout 15s "${adb[@]}" logcat -b all -d -v threadtime 2>/dev/null \
    | rg 'avc: +denied.*path="/data/adbroot".*scontext=u:r:shell:s0.*tcontext=u:object_r:adbroot_data_file:s0.*tclass=dir' \
    > "$output_dir/adbroot_selinux_attestation.txt" || true
  device_value 'service list | grep -i adbroot_service' \
    > "$output_dir/adbroot_service.txt" || true
  if ! rg -q 'tcontext=u:object_r:adbroot_data_file:s0' \
      "$output_dir/adbroot_selinux_attestation.txt" ||
      ! rg -q 'adbroot_service' "$output_dir/adbroot_service.txt"; then
    failures+=("adbroot_attributes_or_label_mismatch")
  fi
fi

device_value 'for p in com.google.android.gms com.android.vending com.google.android.gsf com.google.android.setupwizard; do printf "%s=" "$p"; pm path "$p" | head -n1; done' \
  > "$output_dir/gapps_packages.txt" || true
for package_name in \
  com.google.android.gms \
  com.android.vending \
  com.google.android.gsf \
  com.google.android.setupwizard; do
  if ! rg -q "^${package_name}=package:" "$output_dir/gapps_packages.txt"; then
    failures+=("gapps_package_${package_name}_missing")
  fi
done
device_value 'printf "device_provisioned=%s\nuser_setup_complete=%s\n" "$(settings get global device_provisioned)" "$(settings get secure user_setup_complete)"' \
  > "$output_dir/setup_state.env" || true
if ! rg -q '^device_provisioned=1$' "$output_dir/setup_state.env"; then
  failures+=("device_provisioned_not_1")
fi
if ! rg -q '^user_setup_complete=1$' "$output_dir/setup_state.env"; then
  failures+=("user_setup_complete_not_1")
fi

elapsed=0
while (( elapsed < stable_seconds )); do
  sleep "$sample_seconds"
  elapsed=$((elapsed + sample_seconds))
  row="$(device_value "$row_command" || true)"
  printf '%s|%s\n' "$elapsed" "$row" >> "$output_dir/continuity.psv"
  if [[ -z "$row" ]]; then
    failures+=("transport_loss_at_${elapsed}s")
    continue
  fi

  require_equal "boot_completed_at_${elapsed}s" "$(field "$row" 1)" "$baseline_boot"
  require_equal "slot_at_${elapsed}s" "$(field "$row" 2)" "$baseline_slot"
  require_equal "uid_at_${elapsed}s" "$(field "$row" 3)" "$baseline_uid"
  require_equal "post_mount_at_${elapsed}s" "$(field "$row" 4)" "$baseline_post_mount"
  require_equal "classpath_at_${elapsed}s" "$(field "$row" 5)" "$baseline_classpath"
  require_equal "adbd_replay_at_${elapsed}s" "$(field "$row" 6)" "$baseline_replay"
  require_equal "adbd_pid_at_${elapsed}s" "$(field "$row" 7)" "$baseline_adbd"
  require_equal "credstore_state_at_${elapsed}s" "$(field "$row" 8)" "$baseline_credstore_state"
  require_equal "credstore_pid_at_${elapsed}s" "$(field "$row" 9)" "$baseline_credstore"
  require_equal "bootclasspath_len_at_${elapsed}s" "$(field "$row" 10)" "$baseline_bcp"
  require_equal "dex2oatbootclasspath_len_at_${elapsed}s" "$(field "$row" 11)" "$baseline_d2oat"
  require_equal "boot_id_at_${elapsed}s" "$(field "$row" 12)" "$baseline_boot_id"
  require_equal "system_server_pid_at_${elapsed}s" "$(field "$row" 13)" "$baseline_system_server"
  require_equal "surfaceflinger_pid_at_${elapsed}s" "$(field "$row" 14)" "$baseline_surfaceflinger"
  require_equal "mediaserver_pid_at_${elapsed}s" "$(field "$row" 15)" "$baseline_mediaserver"
  require_equal "dolby_normal_pid_at_${elapsed}s" "$(field "$row" 16)" "$baseline_dolby_normal"
  require_equal "dolby_vision_pid_at_${elapsed}s" "$(field "$row" 17)" "$baseline_dolby_vision"
done

timeout 15s "${adb[@]}" logcat -b crash -d > "$output_dir/crash_buffer.txt" 2>&1 || \
  failures+=("crash_buffer_read_failed")
crash_size="$(stat -c %s "$output_dir/crash_buffer.txt")"
crash_classification="empty"
if [[ "$crash_size" != "0" ]]; then
  crash_classification="unexpected"
  sf_crash_count="$(rg -c 'Fatal signal 6 \(SIGABRT\).*\(surfaceflinger\), pid [0-9]+ \(surfaceflinger\)' \
    "$output_dir/crash_buffer.txt" || true)"
  sf_crash_pid="$(sed -n 's/.*pid \([0-9][0-9]*\) (surfaceflinger).*/\1/p' \
    "$output_dir/crash_buffer.txt" | head -n1)"
  timeout 30s "${adb[@]}" logcat -b all -d -v threadtime \
    > "$output_dir/boot_lifecycle_logcat.txt" 2>&1 || \
    failures+=("boot_lifecycle_logcat_read_failed")
  composer_restart_count="$(rg -c 'TB321FU_COMPOSER_RESTART_BEFORE_ZYGOTE' \
    "$output_dir/boot_lifecycle_logcat.txt" || true)"
  all_sf_crash_count="$(rg -c 'Fatal signal 6 \(SIGABRT\).*\(surfaceflinger\), pid [0-9]+ \(surfaceflinger\)' \
    "$output_dir/boot_lifecycle_logcat.txt" || true)"
  rg 'TB321FU_COMPOSER_RESTART_BEFORE_ZYGOTE|Fatal signal 6 \(SIGABRT\).*surfaceflinger' \
    "$output_dir/boot_lifecycle_logcat.txt" \
    > "$output_dir/expected_prezygote_composer_restart.txt" || true
  if [[ "$sf_crash_count" == "1" && "$composer_restart_count" == "1" &&
        "$all_sf_crash_count" == "1" && -n "$sf_crash_pid" &&
        "$sf_crash_pid" != "$baseline_surfaceflinger" ]]; then
    crash_classification="expected_prezygote_composer_restart_only"
  else
    failures+=("crash_buffer_nonempty_${crash_size}_bytes")
  fi
fi

"${adb[@]}" shell lshal 2>/dev/null \
  | rg 'android.hardware.media.c2@1.0::IComponentStore/default9' \
  > "$output_dir/default9_lshal.txt" || true
"${adb[@]}" shell lshal 2>/dev/null \
  | rg 'android.hardware.media.c2@1.0::IComponentStore/dolby' \
  > "$output_dir/dolby_lshal.txt" || true
default9_owner="$(awk 'NF {print $NF}' "$output_dir/default9_lshal.txt" | tail -n1)"
dolby_owner="$(awk 'NF {print $NF}' "$output_dir/dolby_lshal.txt" | tail -n1)"
require_equal default9_owner "$default9_owner" "$baseline_dolby_normal"
require_equal dolby_owner "$dolby_owner" "$baseline_dolby_vision"

if (( ${#failures[@]} > 0 )); then
  {
    printf 'status=fail\n'
    printf 'classification=m9411_dev_closure_runtime_check_fail\n'
    printf 'failure_count=%s\n' "${#failures[@]}"
    printf 'failures=%s\n' "$(IFS=,; echo "${failures[*]}")"
    printf 'stable_seconds=%s\n' "$stable_seconds"
    printf 'crash_buffer_size=%s\n' "$crash_size"
  } > "$output_dir/summary.env"
  cat "$output_dir/summary.env"
  exit 11
fi

{
  printf 'status=pass\n'
  printf 'classification=m9411_dev_closure_runtime_check_pass\n'
  printf 'failure_count=0\n'
  printf 'stable_seconds=%s\n' "$stable_seconds"
  printf 'slot=%s\n' "$baseline_slot"
  printf 'uid=%s\n' "$baseline_uid"
  printf 'boot_id=%s\n' "$baseline_boot_id"
  printf 'adbd_pid=%s\n' "$baseline_adbd"
  printf 'credstore_pid=%s\n' "$baseline_credstore"
  printf 'system_server_pid=%s\n' "$baseline_system_server"
  printf 'surfaceflinger_pid=%s\n' "$baseline_surfaceflinger"
  printf 'mediaserver_pid=%s\n' "$baseline_mediaserver"
  printf 'dolby_normal_pid=%s\n' "$baseline_dolby_normal"
  printf 'dolby_vision_pid=%s\n' "$baseline_dolby_vision"
  printf 'bootclasspath_len=%s\n' "$baseline_bcp"
  printf 'dex2oatbootclasspath_len=%s\n' "$baseline_d2oat"
  printf 'default9_owner=%s\n' "$default9_owner"
  printf 'dolby_owner=%s\n' "$dolby_owner"
  printf 'crash_buffer_size=%s\n' "$crash_size"
  printf 'crash_classification=%s\n' "$crash_classification"
  printf 'adbroot_verification=%s\n' "$adbroot_verification"
  printf 'gapps_packages=present\n'
  printf 'setup_state=preserved_1_1\n'
  printf 'device_mutation=none\n'
} > "$output_dir/summary.env"
cat "$output_dir/summary.env"
