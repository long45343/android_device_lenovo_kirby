#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
product_out="$repo_root/out/target/product/kirby"
artifact_dir=""
dry_run=0
jobs=""

usage() {
  cat <<'EOF'
Usage: tb321fu_source_gki_build_bootimage.sh [options]

Options:
  --artifact-dir DIR    Output artifact directory.
  -j N                  Pass -jN to m.
  --dry-run             Print the planned build steps without changing files.
  -h, --help            Show this help.

This wrapper standardizes source-GKI bootimage generation:

1. Run the source-GKI static contract preflight.
2. Back up the previous generated boot/vbmeta artifacts.
3. Run the boot-chain checker before build.
4. Build bootimage using the project default environment.
5. Record boot image hash and RFKILL config evidence.
6. Generate matching Phase3 AVB into the artifact directory.
7. Run the boot-chain checker against the generated Phase3 AVB.

It does not flash, reboot, use adb/fastboot, wipe data, modify metadata, or
touch slot-B Recovery.
EOF
}

while (($#)); do
  case "$1" in
    --artifact-dir)
      artifact_dir="$2"
      shift 2
      ;;
    -j)
      jobs="$2"
      shift 2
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

if [[ -n "$jobs" ]] && ! [[ "$jobs" =~ ^[0-9]+$ ]]; then
  echo "-j expects a positive integer" >&2
  exit 2
fi

if [[ -z "$artifact_dir" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/source_gki_bootimage_build_$(date +%Y%m%d_%H%M%S)"
fi

contract_check="$repo_root/device/lenovo/kirby/tools/tb321fu_source_gki_contract_check.sh"
phase3_avb_script="$repo_root/device/lenovo/kirby/tools/generate_tb321fu_phase3_avb.sh"
boot_chain_check="$repo_root/tools/tb321fu/check_boot_chain.py"

if (( dry_run )); then
  cat <<EOF
dry_run=1
repo_root=$repo_root
product_out=$product_out
artifact_dir=$artifact_dir
jobs=${jobs:-default}
planned_actions=contract_preflight,backup_previous_images,prebuild_boot_chain_check,m_bootimage,hash_record,phase3_avb_generation,phase3_boot_chain_check
device_mutation=none
flash=none
reboot=none
adb=none
fastboot=none
EOF
  exit 0
fi

mkdir -p "$artifact_dir/prebuild_backup"

{
  printf 'artifact_dir=%s\n' "$artifact_dir"
  printf 'repo_root=%s\n' "$repo_root"
  printf 'product_out=%s\n' "$product_out"
  printf 'start=%s\n' "$(date -Is)"
} > "$artifact_dir/run_config.txt"

"$contract_check" > "$artifact_dir/source_gki_contract_check.txt" 2>&1

{
  date -Is
  for name in boot.img vbmeta.img vbmeta_system.img init_boot.img vendor_boot.img dtbo.img; do
    if [[ -f "$product_out/$name" ]]; then
      cp -a "$product_out/$name" "$artifact_dir/prebuild_backup/$name"
      sha256sum "$product_out/$name" "$artifact_dir/prebuild_backup/$name"
    else
      printf 'missing_previous=%s\n' "$name"
    fi
  done
} > "$artifact_dir/prebuild_backup/summary.txt" 2>&1

python3 "$boot_chain_check" --checks all > "$artifact_dir/check_boot_chain_before_build.txt" 2>&1

build_target=(m bootimage)
if [[ -n "$jobs" ]]; then
  build_target=(m "-j${jobs}" bootimage)
fi

(
  cd "$repo_root"
  set +u
  source build/envsetup.sh >/dev/null
  lunch lineage_kirby-bp4a-userdebug
  set -u
  export TARGET_PRODUCT=lineage_kirby
  export TARGET_RELEASE=bp4a
  export TARGET_BUILD_VARIANT=userdebug
  export TARGET_BUILD_TYPE=release
  export USE_CCACHE=1
  export CCACHE_EXEC="$(command -v ccache)"
  export ALLOW_MISSING_DEPENDENCIES=true
  export SOONG_ALLOW_MISSING_DEPENDENCIES=true
  "${build_target[@]}"
) > "$artifact_dir/build_bootimage.log" 2>&1

sha256sum "$product_out/boot.img" > "$artifact_dir/postbuild_boot_sha256.txt"
cp -a "$product_out/boot.img" "$artifact_dir/boot.img"

{
  date -Is
  grep -E 'CONFIG_RFKILL|CONFIG_CFG80211|CONFIG_WIRELESS|CONFIG_WLAN' \
    "$product_out/obj/KERNEL_OBJ/.config" || true
  echo
  strings "$product_out/obj/KERNEL_OBJ/vmlinux" 2>/dev/null \
    | grep -E '^rfkill_(alloc|register|destroy|unregister|resume_polling|set_hw_state_reason|blocked)$' \
    || true
} > "$artifact_dir/postbuild_rfkill_config_symbols.txt"

phase3_dir="$artifact_dir/phase3_avb"
mkdir -p "$phase3_dir"
"$phase3_avb_script" \
  --product-out "$product_out" \
  --output-dir "$phase3_dir" > "$artifact_dir/generate_phase3_avb.log" 2>&1
sha256sum "$phase3_dir/vbmeta.img" "$phase3_dir/vbmeta_system.img" > "$artifact_dir/phase3_avb.sha256"

python3 "$boot_chain_check" --avb-dir "$phase3_dir" --checks all \
  > "$artifact_dir/check_boot_chain_phase3_avb.txt" 2>&1

{
  printf 'end=%s\n' "$(date -Is)"
  printf 'classification=source_gki_bootimage_build_pass\n'
  cat "$artifact_dir/postbuild_boot_sha256.txt"
  cat "$artifact_dir/phase3_avb.sha256"
} > "$artifact_dir/summary.txt"

cat "$artifact_dir/summary.txt"
