#!/usr/bin/env bash
set -euo pipefail

serial="${TB321FU_SERIAL:-HA2C5K1V}"
artifact_dir=""
boot_img=""
vbmeta_img=""
rollback_artifact_dir=""
rollback_boot_img=""
rollback_vbmeta_img=""
confirm=0
dry_run=0
reboot_after_flash=1
wait_seconds=60

usage() {
  cat <<'EOF'
Usage: tb321fu_source_gki_flash_boot_vbmeta.sh [options]

Required for normal artifact use:
  --artifact-dir DIR    Source-GKI build artifact from tb321fu_source_gki_build_bootimage.sh.

Required for actual flash:
  --confirm-source-gki-boot-vbmeta-flash

Options:
  --serial SERIAL       Target fastboot serial. Default: HA2C5K1V or TB321FU_SERIAL.
  --boot-img PATH       Override boot image path. Default: <artifact-dir>/boot.img.
  --vbmeta-img PATH     Override vbmeta path. Default: <artifact-dir>/phase3_avb/vbmeta.img.
  --rollback-artifact DIR
                        Known-good source-GKI artifact for rollback notes.
                        Defaults to M8.543 if present.
  --rollback-boot-img PATH
                        Override rollback boot image path.
  --rollback-vbmeta-img PATH
                        Override rollback vbmeta image path.
  --wait-seconds N      Fastboot product polling timeout. Default: 60.
  --no-reboot           Do not reboot after flashing and set_active.
  --dry-run             Print the planned flash without touching the device.
  -h, --help            Show this help.

This wrapper flashes only boot_a and vbmeta_a for source-GKI validation. It does
not flash dtbo, init_boot, vendor_boot, vbmeta_system, logical partitions,
userdata, metadata, or slot-B Recovery.
EOF
}

while (($#)); do
  case "$1" in
    --artifact-dir)
      artifact_dir="$2"
      shift 2
      ;;
    --serial)
      serial="$2"
      shift 2
      ;;
    --boot-img)
      boot_img="$2"
      shift 2
      ;;
    --vbmeta-img)
      vbmeta_img="$2"
      shift 2
      ;;
    --rollback-artifact)
      rollback_artifact_dir="$2"
      shift 2
      ;;
    --rollback-boot-img)
      rollback_boot_img="$2"
      shift 2
      ;;
    --rollback-vbmeta-img)
      rollback_vbmeta_img="$2"
      shift 2
      ;;
    --wait-seconds)
      wait_seconds="$2"
      shift 2
      ;;
    --no-reboot)
      reboot_after_flash=0
      shift
      ;;
    --confirm-source-gki-boot-vbmeta-flash)
      confirm=1
      shift
      ;;
    --dry-run)
      dry_run=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "$artifact_dir" ]]; then
  echo "--artifact-dir is required" >&2
  usage >&2
  exit 2
fi

if ! [[ "$wait_seconds" =~ ^[0-9]+$ ]] || (( wait_seconds < 1 )); then
  echo "--wait-seconds must be a positive integer" >&2
  exit 2
fi

artifact_dir="$(cd "$artifact_dir" && pwd)"
if [[ -z "$boot_img" ]]; then
  boot_img="$artifact_dir/boot.img"
fi
if [[ -z "$vbmeta_img" ]]; then
  vbmeta_img="$artifact_dir/phase3_avb/vbmeta.img"
fi

if [[ ! -f "$boot_img" ]]; then
  echo "missing boot image: $boot_img" >&2
  exit 2
fi
if [[ ! -f "$vbmeta_img" ]]; then
  echo "missing vbmeta image: $vbmeta_img" >&2
  exit 2
fi

default_rollback_artifact="/mnt/ssd2/tb321fu_image_backups/m8543_source_gki_rfkill_builtin_20260713_042753"
if [[ -z "$rollback_artifact_dir" && -d "$default_rollback_artifact" ]]; then
  rollback_artifact_dir="$default_rollback_artifact"
fi

if [[ -n "$rollback_artifact_dir" ]]; then
  rollback_artifact_dir="$(cd "$rollback_artifact_dir" && pwd)"
fi

if [[ -z "$rollback_boot_img" && -n "$rollback_artifact_dir" ]]; then
  if [[ -f "$rollback_artifact_dir/boot_rfkill_builtin.img" ]]; then
    rollback_boot_img="$rollback_artifact_dir/boot_rfkill_builtin.img"
  elif [[ -f "$rollback_artifact_dir/boot.img" ]]; then
    rollback_boot_img="$rollback_artifact_dir/boot.img"
  fi
fi

if [[ -z "$rollback_vbmeta_img" && -n "$rollback_artifact_dir" ]]; then
  if [[ -f "$rollback_artifact_dir/phase3_avb_rfkill_builtin/vbmeta.img" ]]; then
    rollback_vbmeta_img="$rollback_artifact_dir/phase3_avb_rfkill_builtin/vbmeta.img"
  elif [[ -f "$rollback_artifact_dir/phase3_avb/vbmeta.img" ]]; then
    rollback_vbmeta_img="$rollback_artifact_dir/phase3_avb/vbmeta.img"
  fi
fi

rollback_available=0
if [[ -n "$rollback_boot_img" && -n "$rollback_vbmeta_img" && -f "$rollback_boot_img" && -f "$rollback_vbmeta_img" ]]; then
  rollback_available=1
fi

flash_dir="$artifact_dir/flash_boot_vbmeta_$(date +%Y%m%d_%H%M%S)"

if (( dry_run )); then
  cat <<EOF
dry_run=1
serial=$serial
artifact_dir=$artifact_dir
boot_img=$boot_img
vbmeta_img=$vbmeta_img
rollback_artifact_dir=${rollback_artifact_dir:-none}
rollback_boot_img=${rollback_boot_img:-none}
rollback_vbmeta_img=${rollback_vbmeta_img:-none}
rollback_available=$rollback_available
wait_seconds=$wait_seconds
reboot_after_flash=$reboot_after_flash
planned_fastboot_partitions=boot_a,vbmeta_a
planned_set_active=a
touches_dtbo=0
touches_init_boot=0
touches_vendor_boot=0
touches_vbmeta_system=0
touches_logical_partitions=0
touches_userdata=0
touches_metadata=0
touches_slot_b_recovery=0
requires_confirm_flag=--confirm-source-gki-boot-vbmeta-flash
EOF
  exit 0
fi

if (( confirm != 1 )); then
  echo "Refusing to flash without --confirm-source-gki-boot-vbmeta-flash" >&2
  exit 2
fi

mkdir -p "$flash_dir"

{
  printf 'flash_dir=%s\n' "$flash_dir"
  printf 'artifact_dir=%s\n' "$artifact_dir"
  printf 'serial=%s\n' "$serial"
  printf 'boot_img=%s\n' "$boot_img"
  printf 'vbmeta_img=%s\n' "$vbmeta_img"
  printf 'rollback_artifact_dir=%s\n' "${rollback_artifact_dir:-}"
  printf 'rollback_boot_img=%s\n' "${rollback_boot_img:-}"
  printf 'rollback_vbmeta_img=%s\n' "${rollback_vbmeta_img:-}"
  printf 'rollback_available=%s\n' "$rollback_available"
  printf 'start=%s\n' "$(date -Is)"
  sha256sum "$boot_img" "$vbmeta_img"
  if (( rollback_available )); then
    sha256sum "$rollback_boot_img" "$rollback_vbmeta_img"
  fi
} > "$flash_dir/inputs.txt"

if (( rollback_available )); then
  cat > "$flash_dir/rollback_to_known_good.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
serial="\${TB321FU_SERIAL:-$serial}"
fastboot -s "\$serial" getvar product
fastboot -s "\$serial" flash boot_a "$rollback_boot_img"
fastboot -s "\$serial" flash vbmeta_a "$rollback_vbmeta_img"
fastboot -s "\$serial" set_active a
fastboot -s "\$serial" reboot
EOF
  chmod +x "$flash_dir/rollback_to_known_good.sh"
else
  cat > "$flash_dir/rollback_to_known_good.txt" <<EOF
No complete rollback boot/vbmeta pair was available.
Provide --rollback-artifact, --rollback-boot-img, or --rollback-vbmeta-img on the next flash run.
EOF
fi

product_ok=0
for _ in $(seq 1 "$wait_seconds"); do
  if timeout 2 fastboot -s "$serial" getvar product > "$flash_dir/fastboot_getvar_product.txt" 2>&1; then
    if grep -q 'product: kirby' "$flash_dir/fastboot_getvar_product.txt"; then
      product_ok=1
      break
    fi
  fi
  sleep 1
done

if (( product_ok != 1 )); then
  echo "Did not observe fastboot product kirby for serial $serial" >&2
  cat "$flash_dir/fastboot_getvar_product.txt" >&2 || true
  exit 1
fi

fastboot -s "$serial" getvar current-slot > "$flash_dir/fastboot_getvar_current_slot.txt" 2>&1 || true
fastboot -s "$serial" flash boot_a "$boot_img" > "$flash_dir/fastboot_flash_boot_a.txt" 2>&1
fastboot -s "$serial" flash vbmeta_a "$vbmeta_img" > "$flash_dir/fastboot_flash_vbmeta_a.txt" 2>&1
fastboot -s "$serial" set_active a > "$flash_dir/fastboot_set_active_a.txt" 2>&1

if (( reboot_after_flash )); then
  fastboot -s "$serial" reboot > "$flash_dir/fastboot_reboot.txt" 2>&1
else
  printf 'skipped_by_no_reboot=1\n' > "$flash_dir/fastboot_reboot.txt"
fi

{
  printf 'end=%s\n' "$(date -Is)"
  printf 'classification=source_gki_flash_boot_vbmeta_pass\n'
  printf 'flash_dir=%s\n' "$flash_dir"
  printf 'flashed=boot_a,vbmeta_a\n'
  printf 'set_active=a\n'
  printf 'reboot_after_flash=%s\n' "$reboot_after_flash"
  printf 'rollback_available=%s\n' "$rollback_available"
  if (( rollback_available )); then
    printf 'rollback_script=%s\n' "$flash_dir/rollback_to_known_good.sh"
  fi
} > "$flash_dir/summary.txt"

cat "$flash_dir/summary.txt"
