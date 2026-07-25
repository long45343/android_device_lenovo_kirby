#!/bin/bash
set -euo pipefail

SERIAL="${SERIAL:-192.168.200.205:5555}"
ARTIFACT_ROOT="${ARTIFACT_ROOT:-/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files}"

usage() {
  cat >&2 <<'EOF'
Usage:
  tb321fu_run_external_accessory_gate.sh <gate> "<physical-state-note>" [watch-seconds]

Gates:
  usb1_dac_only       port0 USB-DAC, port1 disconnected, Wi-Fi ADB only
  usb2_dac_charge     port0 USB-DAC, port1 charging, Wi-Fi ADB only
  usb3_mouse          USB mouse through intended adapter/hub, Wi-Fi ADB only
  usb4_storage        USB storage through intended adapter/hub, Wi-Fi ADB only
  bt1_hfp             Bluetooth HFP/microphone validation
  media1_youtube      YouTube/windowed playback audio hardening
  thermal1_runaway    abnormal heat/runaway-process hardening

Environment:
  SERIAL              adb serial, default 192.168.200.205:5555
  ARTIFACT_ROOT       artifact root directory
EOF
}

if [ "$#" -lt 2 ] || [ "$#" -gt 3 ]; then
  usage
  exit 2
fi

GATE="$1"
PHYSICAL_STATE="$2"
WATCH_SECONDS="${3:-0}"
STAMP="$(date +%Y%m%d_%H%M%S)"

case "$GATE" in
  usb1_dac_only)
    COLLECTOR="device/lenovo/kirby/tools/tb321fu_collect_usb_role_arbitration_state.sh"
    OUT_DIR="${ARTIFACT_ROOT}/m8346_usb1_port0_dac_only_${STAMP}"
    DEFAULT_WATCH="0"
    ;;
  usb2_dac_charge)
    COLLECTOR="device/lenovo/kirby/tools/tb321fu_collect_usb_role_arbitration_state.sh"
    OUT_DIR="${ARTIFACT_ROOT}/m8346_usb2_port0_dac_port1_charge_${STAMP}"
    DEFAULT_WATCH="0"
    ;;
  usb3_mouse)
    COLLECTOR="device/lenovo/kirby/tools/tb321fu_collect_usb_role_arbitration_state.sh"
    OUT_DIR="${ARTIFACT_ROOT}/m8346_usb3_mouse_${STAMP}"
    DEFAULT_WATCH="0"
    ;;
  usb4_storage)
    COLLECTOR="device/lenovo/kirby/tools/tb321fu_collect_usb_role_arbitration_state.sh"
    OUT_DIR="${ARTIFACT_ROOT}/m8346_usb4_storage_${STAMP}"
    DEFAULT_WATCH="0"
    ;;
  bt1_hfp)
    COLLECTOR="device/lenovo/kirby/tools/tb321fu_collect_bluetooth_hfp_state.sh"
    OUT_DIR="${ARTIFACT_ROOT}/m8346_bt1_hfp_${STAMP}"
    DEFAULT_WATCH=""
    ;;
  media1_youtube)
    COLLECTOR="device/lenovo/kirby/tools/tb321fu_collect_media_playback_audio_state.sh"
    OUT_DIR="${ARTIFACT_ROOT}/m8346_media1_youtube_windowed_${STAMP}"
    DEFAULT_WATCH="120"
    ;;
  thermal1_runaway)
    COLLECTOR="device/lenovo/kirby/tools/tb321fu_collect_thermal_runaway_state.sh"
    OUT_DIR="${ARTIFACT_ROOT}/m8346_thermal1_runaway_${STAMP}"
    DEFAULT_WATCH="120"
    ;;
  *)
    usage
    exit 2
    ;;
esac

if [ ! -x "$COLLECTOR" ]; then
  echo "error: collector is missing or not executable: $COLLECTOR" >&2
  exit 1
fi

if [ "$WATCH_SECONDS" = "0" ] && [ -n "$DEFAULT_WATCH" ]; then
  WATCH_SECONDS="$DEFAULT_WATCH"
fi

mkdir -p "$OUT_DIR"
{
  printf "gate=%s\n" "$GATE"
  printf "serial=%s\n" "$SERIAL"
  printf "timestamp=%s\n" "$STAMP"
  printf "watch_seconds=%s\n" "$WATCH_SECONDS"
  printf "collector=%s\n" "$COLLECTOR"
  printf "physical_state=%s\n" "$PHYSICAL_STATE"
} >"${OUT_DIR}/physical_state.txt"

if [ "$GATE" = "bt1_hfp" ]; then
  "$COLLECTOR" "$SERIAL" "$OUT_DIR"
else
  "$COLLECTOR" "$SERIAL" "$OUT_DIR" "$WATCH_SECONDS"
fi
