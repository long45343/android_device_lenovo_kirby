#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  repair_tb321fu_first_boot_state.sh --recreate-userdata --confirm-recreate-userdata [--serial <serial>] [--diagnosis-summary <file>] [--output-dir <dir>]
  repair_tb321fu_first_boot_state.sh --remove-metadata-key-state --confirm-remove-metadata-key-state [--serial <serial>] [--diagnosis-summary <file>] [--output-dir <dir>]

Destructive TB321FU first-boot repair helper. This script is intentionally
opt-in and performs exactly one destructive action per invocation:

1. recreate userdata using make_f2fs + fsck.f2fs
2. remove /metadata/vold/metadata_encryption after userdata repair has already
   progressed the failure to init_user0_failed

Safety rules:
- Requires adb shell in recovery on slot B safe path.
- Never changes slot B images.
- Never wipes metadata.
- Refuses metadata key removal unless metadata superblock looks sane.
- Refuses action if diagnosis classification does not match, unless --force is used.
EOF
}

serial="HA2C5K1V"
diagnosis_summary=""
output_dir=""
action=""
force=0
confirm_recreate=0
confirm_remove_metadata=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="$2"
      shift 2
      ;;
    --diagnosis-summary)
      diagnosis_summary="$2"
      shift 2
      ;;
    --output-dir)
      output_dir="$2"
      shift 2
      ;;
    --recreate-userdata)
      action="recreate-userdata"
      shift
      ;;
    --remove-metadata-key-state)
      action="remove-metadata-key-state"
      shift
      ;;
    --confirm-recreate-userdata)
      confirm_recreate=1
      shift
      ;;
    --confirm-remove-metadata-key-state)
      confirm_remove_metadata=1
      shift
      ;;
    --force)
      force=1
      shift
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

if [[ -z "$action" ]]; then
  echo "One action is required." >&2
  usage >&2
  exit 1
fi

case "$action" in
  recreate-userdata)
    if [[ "$confirm_recreate" -ne 1 ]]; then
      echo "Refusing to recreate userdata without --confirm-recreate-userdata." >&2
      exit 1
    fi
    ;;
  remove-metadata-key-state)
    if [[ "$confirm_remove_metadata" -ne 1 ]]; then
      echo "Refusing to remove metadata key state without --confirm-remove-metadata-key-state." >&2
      exit 1
    fi
    ;;
esac

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../../../.." && pwd)"
host_adb="$repo_root/out/host/linux-x86/bin/adb"
if [[ -x "$host_adb" ]]; then
  adb_bin="$host_adb"
else
  adb_bin="$(command -v adb)"
fi

if [[ -z "$output_dir" ]]; then
  output_dir="$(mktemp -d /tmp/tb321fu-firstboot-repair-XXXXXX)"
else
  mkdir -p "$output_dir"
  output_dir="$(cd "$output_dir" && pwd)"
fi

trace_file="$output_dir/trace.log"

log() {
  printf '%s %s\n' "$(date +%H:%M:%S)" "$*" | tee -a "$trace_file"
}

summary_value() {
  local key="$1"
  [[ -n "$diagnosis_summary" && -f "$diagnosis_summary" ]] || return 0
  awk -F= -v key="$key" '$1 == key {print substr($0, index($0, "=") + 1)}' "$diagnosis_summary" | tail -n1
}

diagnosis_classification="$(summary_value classification)"

if [[ -n "$diagnosis_summary" && ! -f "$diagnosis_summary" ]]; then
  echo "Diagnosis summary not found: $diagnosis_summary" >&2
  exit 1
fi

if [[ "$force" -ne 1 ]]; then
  if [[ "$action" == "recreate-userdata" && "$diagnosis_classification" != "userdata-invalid" ]]; then
    echo "Refusing userdata recreation without userdata-invalid diagnosis. Use --force to override." >&2
    exit 1
  fi
  if [[ "$action" == "remove-metadata-key-state" && "$diagnosis_classification" != "metadata-key-stale" ]]; then
    echo "Refusing metadata key removal without metadata-key-stale diagnosis. Use --force to override." >&2
    exit 1
  fi
fi

adb_state="$("$adb_bin" devices | awk -v serial="$serial" 'NR > 1 && $1 == serial { print $2 }' | head -n1)"
if [[ -z "$adb_state" ]]; then
  echo "Device $serial is not visible in adb." >&2
  exit 1
fi

slot_suffix="$("$adb_bin" -s "$serial" shell getprop ro.boot.slot_suffix 2>/dev/null | tr -d '\r')"
recovery_state="$("$adb_bin" -s "$serial" shell getprop init.svc.recovery 2>/dev/null | tr -d '\r')"
if [[ "$slot_suffix" != "_b" || "$recovery_state" != "running" ]]; then
  echo "Refusing repair unless device is on slot-B recovery safe path. Observed slot=$slot_suffix recovery=$recovery_state" >&2
  exit 1
fi

case "$action" in
  recreate-userdata)
    if ! "$adb_bin" -s "$serial" shell 'command -v make_f2fs >/dev/null && command -v fsck.f2fs >/dev/null' >"$output_dir/tool_check.txt" 2>"$output_dir/tool_check.err"; then
      echo "Recovery is missing make_f2fs or fsck.f2fs." >&2
      cat "$output_dir/tool_check.err" >&2 || true
      exit 1
    fi
    log "Capturing userdata magic before recreate"
    "$adb_bin" -s "$serial" shell 'dd if=/dev/block/bootdevice/by-name/userdata bs=1 skip=1024 count=16 2>/dev/null | od -An -tx1' >"$output_dir/userdata_before.txt" 2>"$output_dir/userdata_before.err" || true
    log "Recreating userdata with make_f2fs and fsck.f2fs"
    "$adb_bin" -s "$serial" shell 'make_f2fs -g android -f /dev/block/bootdevice/by-name/userdata && fsck.f2fs -f /dev/block/bootdevice/by-name/userdata' >"$output_dir/recreate_userdata.log" 2>"$output_dir/recreate_userdata.err"
    "$adb_bin" -s "$serial" shell 'dd if=/dev/block/bootdevice/by-name/userdata bs=1 skip=1024 count=16 2>/dev/null | od -An -tx1' >"$output_dir/userdata_after.txt" 2>"$output_dir/userdata_after.err" || true
    log "Done. Reboot slot A and re-run first-boot diagnosis before considering metadata key removal."
    ;;
  remove-metadata-key-state)
    log "Validating metadata superblock before key removal"
    "$adb_bin" -s "$serial" shell 'dd if=/dev/block/bootdevice/by-name/metadata bs=1 skip=1024 count=16 2>/dev/null | od -An -tx1' >"$output_dir/metadata_before.txt" 2>"$output_dir/metadata_before.err" || true
    if ! grep -q '^ 10 20 f5 f2' "$output_dir/metadata_before.txt" && ! grep -q '^10 20 f5 f2' "$output_dir/metadata_before.txt"; then
      echo "Metadata superblock does not look valid; refusing key removal." >&2
      exit 1
    fi
    "$adb_bin" -s "$serial" shell 'mkdir -p /mnt/metadata && mount -t f2fs /dev/block/by-name/metadata /mnt/metadata 2>/dev/null || true; ls -la /mnt/metadata/vold/metadata_encryption/key 2>/dev/null || true' >"$output_dir/metadata_key_before.txt" 2>"$output_dir/metadata_key_before.err" || true
    log "Removing /metadata/vold/metadata_encryption"
    "$adb_bin" -s "$serial" shell 'mkdir -p /mnt/metadata && mount -t f2fs /dev/block/by-name/metadata /mnt/metadata 2>/dev/null || true; rm -rf /mnt/metadata/vold/metadata_encryption' >"$output_dir/remove_metadata_key_state.log" 2>"$output_dir/remove_metadata_key_state.err"
    "$adb_bin" -s "$serial" shell 'ls -la /mnt/metadata/vold 2>/dev/null || true' >"$output_dir/metadata_vold_after.txt" 2>"$output_dir/metadata_vold_after.err" || true
    log "Done. Reboot slot A and re-run first-boot diagnosis to confirm recovery no longer reaches init_user0_failed."
    ;;
esac

printf 'output_dir=%s\n' "$output_dir"
