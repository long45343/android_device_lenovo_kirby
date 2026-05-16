#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: diagnose_tb321fu_first_boot_state.sh [--serial <serial>] [--output-dir <dir>]

Collect high-signal TB321FU first-boot state evidence without modifying device state.

Priority order:
1. fastboot slot vars when the device is in fastboot
2. if recovery adb is visible, recovery reason and non-destructive block checks
3. if normal adb is visible, record that the device already reached normal system

Classification values:
- userdata-invalid
- metadata-key-stale
- inconclusive
- normal-system
- fastboot-return-inconclusive

This script never formats userdata, removes metadata keys, wipes metadata, or
changes the active slot.
EOF
}

serial="HA2C5K1V"
output_dir=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="$2"
      shift 2
      ;;
    --output-dir)
      output_dir="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../../../.." && pwd)"
host_fastboot="$repo_root/out/host/linux-x86/bin/fastboot"
host_adb="$repo_root/out/host/linux-x86/bin/adb"
if [[ -x "$host_fastboot" ]]; then
  fastboot_bin="$host_fastboot"
else
  fastboot_bin="$(command -v fastboot)"
fi
if [[ -x "$host_adb" ]]; then
  adb_bin="$host_adb"
else
  adb_bin="$(command -v adb)"
fi

if [[ -z "$output_dir" ]]; then
  output_dir="$(mktemp -d /tmp/tb321fu-firstboot-diagnose-XXXXXX)"
else
  mkdir -p "$output_dir"
  output_dir="$(cd "$output_dir" && pwd)"
fi

summary_file="$output_dir/summary.txt"
trace_file="$output_dir/trace.log"

log() {
  printf '%s %s\n' "$(date +%H:%M:%S)" "$*" | tee -a "$trace_file"
}

write_summary_kv() {
  printf '%s=%s\n' "$1" "$2" >>"$summary_file"
}

read_first_line() {
  local path="$1"
  if [[ -s "$path" ]]; then
    head -n1 "$path" | tr -d '\r'
  fi
}

fastboot_transport="$("$fastboot_bin" devices | awk -v serial="$serial" '$1 == serial { print $2 }' | head -n1)"
adb_state="$("$adb_bin" devices | awk -v serial="$serial" 'NR > 1 && $1 == serial { print $2 }' | head -n1)"

: >"$summary_file"
write_summary_kv "serial" "$serial"
write_summary_kv "output_dir" "$output_dir"

if [[ -n "$fastboot_transport" ]]; then
  log "Detected fastboot transport: $fastboot_transport"
  {
    for key in current-slot is-userspace product unlocked slot-unbootable:a slot-retry-count:a \
      slot-successful:a slot-unbootable:b slot-retry-count:b slot-successful:b; do
      echo "--- $key ---"
      "$fastboot_bin" -s "$serial" getvar "$key" 2>&1 || true
    done
  } >"$output_dir/fastboot_getvars.txt"

  current_slot="$(awk -F': ' '/current-slot:/ {print $2}' "$output_dir/fastboot_getvars.txt" | tail -n1)"
  slot_unbootable_a="$(awk -F': ' '/slot-unbootable:a:/ {print $2}' "$output_dir/fastboot_getvars.txt" | tail -n1)"
  slot_retry_a="$(awk -F': ' '/slot-retry-count:a:/ {print $2}' "$output_dir/fastboot_getvars.txt" | tail -n1)"
  slot_successful_a="$(awk -F': ' '/slot-successful:a:/ {print $2}' "$output_dir/fastboot_getvars.txt" | tail -n1)"

  classification="fastboot-return-inconclusive"
  explanation="Device returned to fastboot before adb-visible recovery/system classification."

  write_summary_kv "transport" "fastboot"
  write_summary_kv "current_slot" "${current_slot:-unknown}"
  write_summary_kv "slot_unbootable_a" "${slot_unbootable_a:-unknown}"
  write_summary_kv "slot_retry_a" "${slot_retry_a:-unknown}"
  write_summary_kv "slot_successful_a" "${slot_successful_a:-unknown}"
  write_summary_kv "classification" "$classification"
  write_summary_kv "explanation" "$explanation"
  cat "$summary_file"
  exit 0
fi

if [[ -z "$adb_state" ]]; then
  log "No fastboot or adb transport detected"
  write_summary_kv "transport" "none"
  write_summary_kv "classification" "inconclusive"
  write_summary_kv "explanation" "No device transport was visible at collection time."
  cat "$summary_file"
  exit 0
fi

log "Detected adb transport: $adb_state"
write_summary_kv "transport" "adb"
write_summary_kv "adb_state" "$adb_state"

"$adb_bin" -s "$serial" shell getprop ro.build.type >"$output_dir/shell_probe.txt" 2>"$output_dir/shell_probe.err" || true
if [[ -s "$output_dir/shell_probe.txt" ]]; then
  shell_usable="yes"
else
  shell_usable="no"
fi
write_summary_kv "shell_usable" "$shell_usable"

for spec in \
  "ro.boot.slot_suffix|slot_suffix" \
  "ro.bootmode|bootmode" \
  "ro.build.fingerprint|build_fingerprint" \
  "ro.product.device|product_device" \
  "ro.build.type|build_type" \
  "ro.debuggable|debuggable" \
  "ro.adb.secure|adb_secure" \
  "ro.lineage.version|lineage_version" \
  "ro.boot.verifiedbootstate|verifiedbootstate" \
  "ro.boot.veritymode|veritymode" \
  "service.adb.root|service_adb_root" \
  "init.svc.adbd|init_svc_adbd" \
  "init.svc.recovery|init_svc_recovery" \
  "sys.boot_completed|sys_boot_completed"; do
  key="${spec%%|*}"
  name="${spec##*|}"
  "$adb_bin" -s "$serial" shell getprop "$key" >"$output_dir/getprop_$name.txt" 2>"$output_dir/getprop_$name.err" || true
  write_summary_kv "$name" "$(read_first_line "$output_dir/getprop_$name.txt")"
done

if [[ "$adb_state" == "device" && "$(read_first_line "$output_dir/getprop_sys_boot_completed.txt")" == "1" ]]; then
  write_summary_kv "classification" "normal-system"
  write_summary_kv "explanation" "Device reached normal Android with sys.boot_completed=1."
  cat "$summary_file"
  exit 0
fi

if [[ "$shell_usable" != "yes" ]]; then
  write_summary_kv "classification" "inconclusive"
  write_summary_kv "explanation" "adb transport is visible but adb shell is unusable; capture shell_probe.err and first-transport evidence before switching to slot-B safe path."
  cat "$summary_file"
  exit 0
fi

"$adb_bin" -s "$serial" shell cat /tmp/recovery.log >"$output_dir/tmp_recovery.log" 2>"$output_dir/tmp_recovery.log.err" || true
"$adb_bin" -s "$serial" shell 'dd if=/dev/block/bootdevice/by-name/userdata bs=1 skip=1024 count=16 2>/dev/null | od -An -tx1' >"$output_dir/userdata_1024_hex.txt" 2>"$output_dir/userdata_1024_hex.err" || true
"$adb_bin" -s "$serial" shell 'dd if=/dev/block/bootdevice/by-name/metadata bs=1 skip=1024 count=16 2>/dev/null | od -An -tx1' >"$output_dir/metadata_1024_hex.txt" 2>"$output_dir/metadata_1024_hex.err" || true
"$adb_bin" -s "$serial" shell 'mkdir -p /mnt/metadata && mount -t f2fs -o ro /dev/block/by-name/metadata /mnt/metadata 2>/dev/null || true; ls -la /mnt/metadata/vold/metadata_encryption/key 2>/dev/null || true' >"$output_dir/metadata_key_listing.txt" 2>"$output_dir/metadata_key_listing.err" || true
"$adb_bin" -s "$serial" shell 'ls -la /cache/recovery 2>/dev/null || ls -la /mnt/cache/recovery 2>/dev/null || true' >"$output_dir/cache_recovery_listing.txt" 2>"$output_dir/cache_recovery_listing.err" || true
"$adb_bin" -s "$serial" shell 'ls -la /metadata/recovery 2>/dev/null || ls -la /mnt/metadata/recovery 2>/dev/null || true' >"$output_dir/metadata_recovery_listing.txt" 2>"$output_dir/metadata_recovery_listing.err" || true

userdata_magic="$(tr -s ' ' ' ' <"$output_dir/userdata_1024_hex.txt" | sed 's/^ *//' | head -n1)"
metadata_magic="$(tr -s ' ' ' ' <"$output_dir/metadata_1024_hex.txt" | sed 's/^ *//' | head -n1)"
write_summary_kv "userdata_magic" "$userdata_magic"
write_summary_kv "metadata_magic" "$metadata_magic"

if grep -q 'encrypted_key' "$output_dir/metadata_key_listing.txt" 2>/dev/null; then
  metadata_keys_present="yes"
else
  metadata_keys_present="no"
fi
write_summary_kv "metadata_keys_present" "$metadata_keys_present"

reason_line="$(grep -E -- '--reason=|reason is \[' "$output_dir/tmp_recovery.log" 2>/dev/null | head -n1 || true)"
boot_command_line="$(grep -E 'Boot command:' "$output_dir/tmp_recovery.log" 2>/dev/null | head -n1 || true)"
write_summary_kv "boot_command_line" "$boot_command_line"
write_summary_kv "reason_line" "$reason_line"

classification="inconclusive"
explanation="Recovery evidence did not yet meet a deterministic first-boot repair classification."

if grep -q 'init_user0_failed' "$output_dir/tmp_recovery.log" 2>/dev/null && \
   grep -q '^10 20 f5 f2' "$output_dir/metadata_1024_hex.txt" 2>/dev/null && \
   [[ "$metadata_keys_present" == "yes" ]]; then
  classification="metadata-key-stale"
  explanation="Recovery log reached init_user0_failed and metadata key state is present on valid metadata."
elif grep -q 'Invalid f2fs superblock' "$output_dir/tmp_recovery.log" 2>/dev/null && \
     ! grep -q '^10 20 f5 f2' "$output_dir/userdata_1024_hex.txt" 2>/dev/null; then
  classification="userdata-invalid"
  explanation="Recovery log shows invalid userdata f2fs and userdata magic does not look like valid f2fs."
fi

write_summary_kv "classification" "$classification"
write_summary_kv "explanation" "$explanation"

cat "$summary_file"
