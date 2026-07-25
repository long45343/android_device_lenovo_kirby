#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat >&2 <<'USAGE'
Usage:
  tb321fu_m8365_stage_drop_device_bounce_candidate.sh --yes [--artifact-root DIR]

Stages the M8.365 C1 DEVICE-bounce drop dwc3-msm.ko candidate into the active
vendor_ramdisk override path. This does not build, flash, or touch the device.

The --yes flag is required so the candidate cannot be activated accidentally.
USAGE
}

confirm=0
artifact_root="/mnt/ssd2/tb321fu_image_backups"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --yes)
      confirm=1
      shift
      ;;
    --artifact-root)
      artifact_root="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      usage
      exit 2
      ;;
  esac
done

if [[ "$confirm" != 1 ]]; then
  usage
  exit 2
fi

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
stock_module="$repo_root/device/lenovo/kirby/prebuilt/vendor_ramdisk/lib/modules/dwc3-msm.ko"
override_module="$repo_root/device/lenovo/kirby/prebuilt/overrides/vendor_ramdisk/lib/modules/dwc3-msm.ko"
generator="$repo_root/device/lenovo/kirby/tools/tb321fu_m8365_make_dwc3_drop_device_bounce_candidate.py"
patch_offset=$((0x2b38 + 0x9000))

if [[ ! -f "$stock_module" ]]; then
  echo "missing stock module: $stock_module" >&2
  exit 3
fi
if [[ ! -x "$generator" ]]; then
  echo "missing executable generator: $generator" >&2
  exit 3
fi

artifact="$artifact_root/m8365_stage_drop_device_bounce_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$artifact"

if [[ -f "$override_module" ]]; then
  cp -a "$override_module" "$artifact/previous_active_dwc3-msm.ko"
  before="$(dd if="$override_module" bs=1 skip="$patch_offset" count=32 2>/dev/null | od -An -tx1 -v | tr -d ' \n')"
else
  before="missing"
fi

"$generator" --input "$stock_module" --output "$artifact/dwc3-msm.ko" \
  | tee "$artifact/generate_candidate.log"
mkdir -p "$(dirname "$override_module")"
cp -a "$artifact/dwc3-msm.ko" "$override_module"

after_window="$(dd if="$override_module" bs=1 skip="$patch_offset" count=32 2>/dev/null | od -An -tx1 -v | tr -d ' \n')"
sha256sum "$stock_module" "$override_module" "$artifact/dwc3-msm.ko" \
  > "$artifact/SHA256SUMS"
{
  echo "artifact=$artifact"
  echo "previous_active_patch_window=$before"
  echo "active_patch_window=$after_window"
  echo "override_module=$override_module"
} | tee "$artifact/stage_summary.txt"
