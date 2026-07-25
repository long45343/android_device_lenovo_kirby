#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat >&2 <<'USAGE'
Usage:
  tb321fu_m8355_wait_and_rollback_dwc3_force_host.sh [--timeout-seconds N] [--poll-seconds N]

Waits for TB321FU bootloader fastboot, then invokes the scoped M8.355 rollback
helper. This helper does not bypass the rollback helper's product and slot
checks; it only removes the need to manually time the command after physical
fastboot entry.

Environment:
  SERIAL    fastboot serial, default HA2C5K1V
  FASTBOOT  fastboot binary, default fastboot
USAGE
}

serial="${SERIAL:-HA2C5K1V}"
fastboot_bin="${FASTBOOT:-fastboot}"
timeout_seconds=600
poll_seconds=2

while [[ $# -gt 0 ]]; do
  case "$1" in
    --timeout-seconds)
      timeout_seconds="$2"
      shift 2
      ;;
    --poll-seconds)
      poll_seconds="$2"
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

case "$timeout_seconds" in
  ''|*[!0-9]*)
    echo "timeout-seconds must be a non-negative integer" >&2
    exit 2
    ;;
esac
case "$poll_seconds" in
  ''|*[!0-9]*)
    echo "poll-seconds must be a positive integer" >&2
    exit 2
    ;;
esac
if [[ "$poll_seconds" -le 0 ]]; then
  echo "poll-seconds must be > 0" >&2
  exit 2
fi

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
rollback_helper="$repo_root/device/lenovo/kirby/tools/tb321fu_m8355_rollback_dwc3_force_host.sh"
if [[ ! -x "$rollback_helper" ]]; then
  echo "missing executable rollback helper: $rollback_helper" >&2
  exit 3
fi

start_epoch="$(date +%s)"
echo "waiting for kirby fastboot on serial $serial"
while true; do
  now_epoch="$(date +%s)"
  elapsed=$((now_epoch - start_epoch))
  if [[ "$timeout_seconds" -gt 0 && "$elapsed" -gt "$timeout_seconds" ]]; then
    echo "timeout waiting for fastboot after ${timeout_seconds}s" >&2
    exit 4
  fi

  product_out="$("$fastboot_bin" -s "$serial" getvar product 2>&1 || true)"
  if grep -q 'product: kirby' <<<"$product_out"; then
    echo "$product_out"
    echo "kirby fastboot detected after ${elapsed}s; running scoped rollback"
    exec "$rollback_helper"
  fi

  printf 'elapsed=%ss status=waiting\n' "$elapsed"
  sleep "$poll_seconds"
done
