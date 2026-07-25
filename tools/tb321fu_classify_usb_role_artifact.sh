#!/bin/bash
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
Usage:
  tb321fu_classify_usb_role_artifact.sh <artifact-dir> [output-file]

Classifies a read-only USB role/arbitration artifact produced by:
  - tb321fu_collect_usb_role_arbitration_state.sh
  - tb321fu_collect_usb_accessory_state.sh
  - tb321fu_run_external_accessory_gate.sh
EOF
}

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
  usage
  exit 2
fi

ART="$1"
OUT="${2:-}"

if [ ! -d "$ART" ]; then
  echo "error: artifact directory not found: $ART" >&2
  exit 1
fi

first_existing() {
  local p
  for p in "$@"; do
    if [ -f "$p" ]; then
      printf '%s\n' "$p"
      return 0
    fi
  done
  return 1
}

USB_ROLE_FILE="$(first_existing "$ART/snapshot_usb_role_udc_dwc3.txt" "$ART/usb_role_udc.txt" 2>/dev/null || true)"
TYPEC_FILE="$(first_existing "$ART/snapshot_typec.txt" "$ART/typec.txt" 2>/dev/null || true)"
USB_BUS_FILE="$(first_existing "$ART/snapshot_usb_bus_audio_input_block.txt" "$ART/usb_devices.txt" 2>/dev/null || true)"
AUDIO_FILE="$(first_existing "$ART/audio.txt" 2>/dev/null || true)"
DMESG_FILE="$(first_existing "$ART/snapshot_dmesg_usb_role.txt" "$ART/focused_dmesg.txt" 2>/dev/null || true)"
PHYSICAL_FILE="$ART/physical_state.txt"

section_value_after_marker() {
  local file="$1"
  local marker="$2"
  local key="$3"
  awk -v marker="$marker" -v key="$key" '
    $0 ~ marker { in_section=1; next }
    in_section && /^-- / { in_section=0 }
    in_section && index($0, key "=") == 1 {
      sub("^" key "=", "", $0)
      print
      exit
    }
  ' "$file" 2>/dev/null || true
}

line_value() {
  local file="$1"
  local key="$2"
  grep -m1 -F "$key=" "$file" 2>/dev/null | sed "s/^.*$key=//" || true
}

port_section_present() {
  local file="$1"
  local port="$2"
  grep -q "== /sys/class/typec/${port} ==" "$file" 2>/dev/null
}

port_value() {
  local file="$1"
  local port="$2"
  local key="$3"
  awk -v header="== /sys/class/typec/"$port" ==" -v key="$key" '
    $0 == header { in_section=1; next }
    in_section && /^== / { in_section=0 }
    in_section && index($0, key "=") == 1 {
      sub("^" key "=", "", $0)
      print
      exit
    }
  ' "$file" 2>/dev/null || true
}

usb_role="unknown"
dwc3_mode="unknown"
udc="unknown"
udc_state="unknown"
port0_data="unknown"
port0_power="unknown"
port1_partner="unknown"
usb_devices="unknown"
usb_audio="unknown"
last_ucsi="none"
last_tb321fu_usb_role="none"
c1_data="unknown"
c2_data="unknown"
ucsi_usb="unknown"
ucsi_dev_type="unknown"

if [ -n "$USB_ROLE_FILE" ]; then
  usb_role="$(section_value_after_marker "$USB_ROLE_FILE" "a600000\\.ssusb-role-switch" "role")"
  [ -n "$usb_role" ] || usb_role="$(line_value "$USB_ROLE_FILE" "/sys/class/usb_role/a600000.ssusb-role-switch/role")"
  [ -n "$usb_role" ] || usb_role="unknown"
  dwc3_mode="$(line_value "$USB_ROLE_FILE" "/sys/bus/platform/devices/a600000.ssusb/mode")"
  [ -n "$dwc3_mode" ] || dwc3_mode="unknown"
  udc="$(line_value "$USB_ROLE_FILE" "/config/usb_gadget/g1/UDC")"
  [ -n "$udc" ] || udc="unknown"
  udc_state="$(section_value_after_marker "$USB_ROLE_FILE" "a600000\\.dwc3" "state")"
  [ -n "$udc_state" ] || udc_state="unknown"
fi

if [ -n "$TYPEC_FILE" ]; then
  port0_data="$(port_value "$TYPEC_FILE" "port0" "data_role")"
  [ -n "$port0_data" ] || port0_data="unknown"
  port0_power="$(port_value "$TYPEC_FILE" "port0" "power_role")"
  [ -n "$port0_power" ] || port0_power="unknown"
  if port_section_present "$TYPEC_FILE" "port1-partner"; then
    port1_partner="present"
  else
    port1_partner="absent"
  fi
fi

if [ -n "$USB_BUS_FILE" ]; then
  if grep -q "idVendor=" "$USB_BUS_FILE" 2>/dev/null; then
    usb_devices="present"
  elif grep -q "total 0" "$USB_BUS_FILE" 2>/dev/null; then
    usb_devices="absent"
  else
    usb_devices="unknown"
  fi
  if grep -Eiq "usb|dac|audio" "$USB_BUS_FILE" 2>/dev/null; then
    usb_audio="maybe"
  fi
fi

if [ -n "$AUDIO_FILE" ] && grep -Eiq "usb|dac|audio" "$AUDIO_FILE" 2>/dev/null; then
  usb_audio="maybe"
fi
[ "$usb_audio" != "unknown" ] || usb_audio="absent_or_unknown"

if [ -n "$DMESG_FILE" ]; then
  last_ucsi="$(grep -E "\\[LENOVO_UCSI\\]" "$DMESG_FILE" 2>/dev/null | tail -1 || true)"
  [ -n "$last_ucsi" ] || last_ucsi="none"
  last_tb321fu_usb_role="$(grep -E "\\[TB321FU_USB_ROLE\\]" "$DMESG_FILE" 2>/dev/null | tail -1 || true)"
  [ -n "$last_tb321fu_usb_role" ] || last_tb321fu_usb_role="none"
  c1_data="$(printf '%s\n' "$last_ucsi" | sed -n 's/.*c1_data = \\([0-9-]*\\).*/\\1/p')"
  [ -n "$c1_data" ] || c1_data="$(printf '%s\n' "$last_tb321fu_usb_role" | sed -n 's/.*c1_data=\\([0-9-]*\\).*/\\1/p')"
  c2_data="$(printf '%s\n' "$last_ucsi" | sed -n 's/.*c2_data = \\([0-9-]*\\).*/\\1/p')"
  [ -n "$c2_data" ] || c2_data="$(printf '%s\n' "$last_tb321fu_usb_role" | sed -n 's/.*c2_data=\\([0-9-]*\\).*/\\1/p')"
  ucsi_usb="$(printf '%s\n' "$last_ucsi" | sed -n 's/.*usb = \\([0-9-]*\\).*/\\1/p')"
  [ -n "$ucsi_usb" ] || ucsi_usb="$(printf '%s\n' "$last_tb321fu_usb_role" | sed -n 's/.*partner_usb=\\([0-9-]*\\).*/\\1/p')"
  [ -n "$ucsi_usb" ] || ucsi_usb="$(printf '%s\n' "$last_tb321fu_usb_role" | sed -n 's/.*usb_capable=\\([0-9-]*\\).*/\\1/p')"
  ucsi_dev_type="$(printf '%s\n' "$last_ucsi" | sed -n 's/.*dev_type = \\([0-9-]*\\).*/\\1/p')"
  [ -n "$ucsi_dev_type" ] || ucsi_dev_type="$(printf '%s\n' "$last_tb321fu_usb_role" | sed -n 's/.*dev_type=\\([0-9-]*\\).*/\\1/p')"
fi
[ -n "$c1_data" ] || c1_data="unknown"
[ -n "$c2_data" ] || c2_data="unknown"
[ -n "$ucsi_usb" ] || ucsi_usb="unknown"
[ -n "$ucsi_dev_type" ] || ucsi_dev_type="unknown"

classification="unknown"
next_branch="manual review"
warning="none"

if [ "$port1_partner" = "present" ]; then
  warning="port1 partner present; do not use this as port0-only evidence"
fi

if [ "$usb_role" = "host" ] && [ "$usb_devices" = "present" ]; then
  classification="host_enumeration_positive"
  next_branch="physical functional validation for specific class"
elif [ "$usb_role" = "host" ] && [ "$usb_devices" != "present" ]; then
  classification="host_no_enumeration"
  next_branch="DWC3/xHCI/PHY/redriver/repeater host bring-up"
elif [ "$usb_role" != "host" ] && { [ "$c1_data" = "1" ] || [ "$c2_data" = "1" ] || [ "$ucsi_usb" = "1" ]; }; then
  classification="ucsi_usb_capable_but_global_device"
  next_branch="DWC3 MSM C1/C2 role arbitration"
elif [ "$usb_role" != "host" ] && { [ "$last_ucsi" != "none" ] || [ "$last_tb321fu_usb_role" != "none" ]; }; then
  classification="ucsi_non_usb_unknown_or_stale"
  next_branch="UCSI GLINK connector-status/classification"
elif [ "$usb_role" != "host" ] && [ "$last_ucsi" = "none" ] && [ "$last_tb321fu_usb_role" = "none" ]; then
  classification="missing_ucsi_evidence_global_device"
  next_branch="capture/reproduce UCSI connector status first"
fi

emit() {
  printf "artifact=%s\n" "$ART"
  [ -f "$PHYSICAL_FILE" ] && sed 's/^/physical_/' "$PHYSICAL_FILE"
  printf "usb_role=%s\n" "$usb_role"
  printf "dwc3_mode=%s\n" "$dwc3_mode"
  printf "udc=%s\n" "$udc"
  printf "udc_state=%s\n" "$udc_state"
  printf "port0_data_role=%s\n" "$port0_data"
  printf "port0_power_role=%s\n" "$port0_power"
  printf "port1_partner=%s\n" "$port1_partner"
  printf "usb_devices=%s\n" "$usb_devices"
  printf "usb_audio=%s\n" "$usb_audio"
  printf "ucsi_usb=%s\n" "$ucsi_usb"
  printf "ucsi_dev_type=%s\n" "$ucsi_dev_type"
  printf "ucsi_c1_data=%s\n" "$c1_data"
  printf "ucsi_c2_data=%s\n" "$c2_data"
  printf "classification=%s\n" "$classification"
  printf "next_branch=%s\n" "$next_branch"
  printf "warning=%s\n" "$warning"
  printf "last_lenovo_ucsi=%s\n" "$last_ucsi"
  printf "last_tb321fu_usb_role=%s\n" "$last_tb321fu_usb_role"
}

if [ -n "$OUT" ]; then
  emit | tee "$OUT"
else
  emit
fi
