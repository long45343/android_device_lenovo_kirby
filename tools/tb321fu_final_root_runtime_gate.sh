#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: tb321fu_final_root_runtime_gate.sh --output-dir DIR [options]

Options:
  --serial SERIAL              Target ADB serial (default: HA2C5K1V).
  --expected-slot a|b          Expected slot (default: a).
  --expected-incremental VALUE Expected ro.build.version.incremental.
  --output-dir DIR             Evidence directory (required).

Temporarily restarts adbd as root to verify the curated QTI Codec2 binaries,
ComponentStore ownership, StrongBox non-publication, Virtual A/B terminal
state, and current-boot focused fatal boundary. It always returns adbd to the
ordinary non-root shell before exiting.
USAGE
}

serial="HA2C5K1V"
expected_slot="a"
expected_incremental=""
output_dir=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial) serial="$2"; shift 2 ;;
    --expected-slot) expected_slot="$2"; shift 2 ;;
    --expected-incremental) expected_incremental="$2"; shift 2 ;;
    --output-dir) output_dir="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ -z "$output_dir" ]]; then
  echo "--output-dir is required" >&2
  exit 2
fi
if [[ "$expected_slot" != "a" && "$expected_slot" != "b" ]]; then
  echo "--expected-slot must be a or b" >&2
  exit 2
fi

mkdir -p "$output_dir"
adb_scoped=(/usr/bin/adb -s "$serial")
root_active="no"

finish_nonroot() {
  if [[ "$root_active" == "yes" ]]; then
    "${adb_scoped[@]}" unroot >/dev/null 2>&1 || true
    "${adb_scoped[@]}" wait-for-device >/dev/null 2>&1 || true
    root_active="no"
  fi
}
trap finish_nonroot EXIT

state="$("${adb_scoped[@]}" get-state 2>&1 || true)"
if [[ "$state" != "device" ]]; then
  printf 'classification=final_root_runtime_not_ready\nfailure_count=1\nfailure_reasons=adb_state_%s\n' \
    "${state:-missing}" >"$output_dir/summary.env"
  exit 10
fi

"${adb_scoped[@]}" root >"$output_dir/adb_root.txt" 2>&1
root_active="yes"
"${adb_scoped[@]}" wait-for-device
root_uid="$("${adb_scoped[@]}" shell id -u | tr -d '\r')"
if [[ "$root_uid" != "0" ]]; then
  printf 'classification=final_root_runtime_not_ready\nfailure_count=1\nfailure_reasons=adb_root_uid_%s\n' \
    "${root_uid:-missing}" >"$output_dir/summary.env"
  exit 10
fi

device_paths=(
  /vendor/bin/hw/vendor.qti.media.c2@1.0-service
  /vendor/lib64/android.hardware.media.c2@1.0.qti.so
  /vendor/lib64/android.hardware.media.c2@1.1.qti.so
  /vendor/lib64/android.hardware.media.c2@1.2.qti.so
  /vendor/lib64/libcodec2_hidl@1.0.qti.so
  /vendor/lib64/libcodec2_hidl@1.1.qti.so
  /vendor/lib64/libcodec2_hidl@1.2.qti.so
)

cat >"$output_dir/expected_runtime_hashes.txt" <<'EOF'
8b5bffe6149eac2596222af05f9f5577f2a0420f99e4ce12b1e06df6e4db908a  /vendor/bin/hw/vendor.qti.media.c2@1.0-service
0829e82485d992a12981237ecd016a23bce215c3c47544f9b3ab98f752bf7001  /vendor/lib64/android.hardware.media.c2@1.0.qti.so
4a3fd72903e4a88d581d4223b356229916273124095f9509634d564d07747ced  /vendor/lib64/android.hardware.media.c2@1.1.qti.so
53d2c6662b8d9854fba48804da47d527f1b8e0b0722081009db70b368204a828  /vendor/lib64/android.hardware.media.c2@1.2.qti.so
1c8a056e349e5a63d971ed744b0fda642015bf32323dab9750b864cdd173f3cc  /vendor/lib64/libcodec2_hidl@1.0.qti.so
039351291dd6c097fc26170e1b306b1d36df13b61ff3dad94916db395c3076bd  /vendor/lib64/libcodec2_hidl@1.1.qti.so
484374fc4bdc35e918d73bd5188200a57d0b0b3b505fcb92a6a08acd0137c413  /vendor/lib64/libcodec2_hidl@1.2.qti.so
EOF

"${adb_scoped[@]}" shell sha256sum "${device_paths[@]}" | tr -d '\r' \
  >"$output_dir/runtime_hashes.txt"
set +e
diff -u "$output_dir/expected_runtime_hashes.txt" "$output_dir/runtime_hashes.txt" \
  >"$output_dir/runtime_hash_diff.txt"
hash_diff_rc=$?
set -e

"${adb_scoped[@]}" shell lshal -i 2>&1 | tr -d '\r' |
  grep 'android.hardware.media.c2@' |
  grep 'IComponentStore/' >"$output_dir/component_stores.txt" || true
component_store_rows="$(wc -l <"$output_dir/component_stores.txt" | tr -d ' ')"

"${adb_scoped[@]}" shell '
  for pid in $(lshal 2>/dev/null | grep "android.hardware.media.c2@" | grep "IComponentStore/" | sed -n "s/.*[[:space:]]\\([0-9][0-9]*\\)[[:space:]]*$/\\1/p" | sort -nu); do
    printf "%s " "$pid"
    tr "\\000" " " < "/proc/$pid/cmdline" 2>/dev/null || true
    echo
  done
' | tr -d '\r' >"$output_dir/store_owner_cmdlines.txt"

"${adb_scoped[@]}" shell '
  if [ -e /vendor/bin/hw/android.hardware.security.keymint-service-spu-qti ]; then echo strongbox_binary=present; else echo strongbox_binary=absent; fi
  if grep -Rqs "keymint-service-spu-qti" /vendor/etc/init /odm/etc/init 2>/dev/null; then echo strongbox_init=present; else echo strongbox_init=absent; fi
  printf "spu_keymint_pid="; pidof android.hardware.security.keymint-service-spu-qti || true
' | tr -d '\r' >"$output_dir/strongbox_root_check.txt"

"${adb_scoped[@]}" shell '
  echo snapshot_merge_status=$(getprop ro.virtual_ab.snapshot_merge_status)
  echo current_slot=$(bootctl get-current-slot 2>/dev/null)
  echo active_boot_slot=$(bootctl get-active-boot-slot 2>/dev/null)
  echo slot_suffix=$(getprop ro.boot.slot_suffix)
  echo boot_completed=$(getprop sys.boot_completed)
  echo build_incremental=$(getprop ro.build.version.incremental)
  echo crypto_state=$(getprop ro.crypto.state)
  echo selinux=$(getenforce)
  echo update_engine_state=$(getprop init.svc.update_engine)
  echo update_engine_pid=$(pidof update_engine)
  echo cow_mapper_count=$(ls /dev/block/mapper/*-cow 2>/dev/null | wc -l)
' | tr -d '\r' >"$output_dir/snapshot_runtime.env"
"${adb_scoped[@]}" shell 'timeout 15 snapshotctl dump 2>&1 || true' | tr -d '\r' \
  >"$output_dir/snapshotctl_dump.txt"
"${adb_scoped[@]}" shell 'timeout 15 update_engine_client --status 2>&1 || true' | tr -d '\r' \
  >"$output_dir/update_engine_status.txt"

device_epoch="$("${adb_scoped[@]}" shell date +%s | tr -d '\r')"
uptime_seconds="$("${adb_scoped[@]}" shell cut -d. -f1 /proc/uptime | tr -d '\r')"
boot_epoch=$((device_epoch - uptime_seconds - 2))
printf 'device_epoch=%s\nuptime_seconds=%s\nboot_epoch_floor=%s\n' \
  "$device_epoch" "$uptime_seconds" "$boot_epoch" >"$output_dir/current_boot_window.env"
timeout 20s "${adb_scoped[@]}" logcat -b crash -d -v epoch \
  >"$output_dir/crash_buffer_epoch.txt" 2>&1 || true
awk -v start="$boot_epoch" '$1 ~ /^[0-9]+\.[0-9]+$/ && ($1 + 0) >= start' \
  "$output_dir/crash_buffer_epoch.txt" >"$output_dir/current_boot_crash_lines.txt"
timeout 20s "${adb_scoped[@]}" logcat -b all -d -v epoch -T "${boot_epoch}.000" 2>&1 |
  grep -Ei 'Fatal signal [0-9]+|FATAL EXCEPTION|am_crash|am_anr|DEAD_OBJECT|Watchdog.*system_server|vendor\.qti\.media\.c2|media\.audio\.qc\.codec|media\.hwcodec|vendor\.dolby\.media\.c2|android\.hardware\.security\.(keymint|secureclock)|keystore2|SurfaceFlinger.*(fatal|abort|died)' \
  >"$output_dir/current_boot_focused_log.txt" || true

failures=()
[[ "$hash_diff_rc" == "0" ]] || failures+=("codec2_runtime_hashes")
[[ "$component_store_rows" == "9" ]] || failures+=("component_store_rows_${component_store_rows}")
for instance in \
  'android.hardware.media.c2@1.0::IComponentStore/default' \
  'android.hardware.media.c2@1.0::IComponentStore/default2' \
  'android.hardware.media.c2@1.0::IComponentStore/default9' \
  'android.hardware.media.c2@1.0::IComponentStore/dolby' \
  'android.hardware.media.c2@1.0::IComponentStore/software' \
  'android.hardware.media.c2@1.1::IComponentStore/default' \
  'android.hardware.media.c2@1.1::IComponentStore/software' \
  'android.hardware.media.c2@1.2::IComponentStore/default' \
  'android.hardware.media.c2@1.2::IComponentStore/software'; do
  grep -Fxq "$instance" "$output_dir/component_stores.txt" || failures+=("missing_${instance//[ :\/]/_}")
done
grep -Fxq 'strongbox_binary=absent' "$output_dir/strongbox_root_check.txt" || failures+=("strongbox_binary")
grep -Fxq 'strongbox_init=absent' "$output_dir/strongbox_root_check.txt" || failures+=("strongbox_init")
grep -Fxq 'spu_keymint_pid=' "$output_dir/strongbox_root_check.txt" || failures+=("spu_keymint_pid")
if ! grep -Fxq 'snapshot_merge_status=none' "$output_dir/snapshot_runtime.env"; then
  grep -Fq 'Update state: none' "$output_dir/snapshotctl_dump.txt" || failures+=("snapshot_merge_status")
fi
grep -Fxq "current_slot=$([[ "$expected_slot" == a ]] && echo 0 || echo 1)" "$output_dir/snapshot_runtime.env" || failures+=("current_slot")
grep -Fxq "active_boot_slot=$([[ "$expected_slot" == a ]] && echo 0 || echo 1)" "$output_dir/snapshot_runtime.env" || failures+=("active_boot_slot")
grep -Fxq "slot_suffix=_${expected_slot}" "$output_dir/snapshot_runtime.env" || failures+=("slot_suffix")
grep -Fxq 'boot_completed=1' "$output_dir/snapshot_runtime.env" || failures+=("boot_completed")
grep -Fxq 'crypto_state=encrypted' "$output_dir/snapshot_runtime.env" || failures+=("crypto_state")
grep -Fxq 'selinux=Enforcing' "$output_dir/snapshot_runtime.env" || failures+=("selinux")
if [[ -n "$expected_incremental" ]]; then
  grep -Fxq "build_incremental=${expected_incremental}" "$output_dir/snapshot_runtime.env" || failures+=("build_incremental")
fi
[[ ! -s "$output_dir/current_boot_crash_lines.txt" ]] || failures+=("current_boot_crash_buffer")

finish_nonroot
nonroot_uid="$("${adb_scoped[@]}" shell id -u | tr -d '\r')"
[[ "$nonroot_uid" == "2000" ]] || failures+=("final_adb_uid_${nonroot_uid:-missing}")

failure_count="${#failures[@]}"
failure_reasons="none"
classification="final_root_runtime_pass"
if (( failure_count > 0 )); then
  failure_reasons="$(IFS=,; echo "${failures[*]}")"
  classification="final_root_runtime_fail"
fi

{
  printf 'classification=%s\n' "$classification"
  printf 'serial=%s\n' "$serial"
  printf 'expected_slot=%s\n' "$expected_slot"
  printf 'expected_incremental=%s\n' "$expected_incremental"
  printf 'root_uid=%s\n' "$root_uid"
  printf 'final_adb_uid=%s\n' "$nonroot_uid"
  printf 'runtime_hash_rows=%s\n' "$(wc -l <"$output_dir/runtime_hashes.txt" | tr -d ' ')"
  printf 'runtime_hash_diff_rc=%s\n' "$hash_diff_rc"
  printf 'component_store_rows=%s\n' "$component_store_rows"
  printf 'current_boot_crash_count=%s\n' "$(wc -l <"$output_dir/current_boot_crash_lines.txt" | tr -d ' ')"
  printf 'failure_count=%s\n' "$failure_count"
  printf 'failure_reasons=%s\n' "$failure_reasons"
} >"$output_dir/summary.env"

cat "$output_dir/summary.env"
(( failure_count == 0 ))
