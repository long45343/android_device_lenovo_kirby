#!/usr/bin/env bash
set -euo pipefail

serial="HA2C5K1V"
output_dir=""
probe_host="ipv6.google.com"
probe_url="https://www.google.com/generate_204"
ping_count=3
timeout_seconds=8

usage() {
  cat <<'EOF'
Usage: tb321fu_wifi_ipv6_ndp_recurrence_collect.sh [options]

Collect the Wi-Fi IPv6/NDP evidence required before recovering a suspected
TB321FU stale-GUA/default-route recurrence. This helper is read-only: it does
not reconnect Wi-Fi, change routes, clear logs, require root, reboot, flash, or
perform physical operations.

Options:
  --serial SERIAL          ADB serial. Default: HA2C5K1V.
  --output-dir DIR         Artifact directory. Default: timestamped dir.
  --probe-host HOST        IPv6 ping/curl host. Default: ipv6.google.com.
  --probe-url URL          IPv6 curl URL. Default: https://www.google.com/generate_204.
  --ping-count N           Ping packet count. Default: 3.
  --timeout-seconds N      Per network probe timeout. Default: 8.
  -h, --help               Show this help.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="${2:?missing --serial value}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing --output-dir value}"
      shift 2
      ;;
    --probe-host)
      probe_host="${2:?missing --probe-host value}"
      shift 2
      ;;
    --probe-url)
      probe_url="${2:?missing --probe-url value}"
      shift 2
      ;;
    --ping-count)
      ping_count="${2:?missing --ping-count value}"
      shift 2
      ;;
    --timeout-seconds)
      timeout_seconds="${2:?missing --timeout-seconds value}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

case "$ping_count" in
  ''|*[!0-9]*)
    echo "--ping-count must be a positive integer" >&2
    exit 2
    ;;
esac
case "$timeout_seconds" in
  ''|*[!0-9]*)
    echo "--timeout-seconds must be a positive integer" >&2
    exit 2
    ;;
esac

if [[ -z "$output_dir" ]]; then
  output_dir="/mnt/ssd2/tb321fu_image_backups/m9422_wifi_ipv6_ndp_recurrence_collect_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "$output_dir"

adb_cmd=(adb -s "$serial")

run_host() {
  local name="$1"
  shift
  "$@" >"$output_dir/$name" 2>&1 || true
}

run_device() {
  local name="$1"
  shift
  "${adb_cmd[@]}" shell "$@" >"$output_dir/$name" 2>&1 || true
}

kv() {
  local key="$1" file="$2"
  awk -F= -v k="$key" '$1 == k { print $2; exit }' "$file" 2>/dev/null || true
}

has_nonempty_match() {
  local pattern="$1" file="$2"
  grep -Eq "$pattern" "$file" 2>/dev/null
}

run_host adb_state.txt "${adb_cmd[@]}" get-state
run_host adb_wait.txt "${adb_cmd[@]}" wait-for-device

run_device device_state.txt '
printf "uid=%s\n" "$(id -u)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "boot_id=%s\n" "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
printf "wifi_on=%s\n" "$(settings get global wifi_on 2>/dev/null)"
printf "airplane_mode_on=%s\n" "$(settings get global airplane_mode_on 2>/dev/null)"
printf "power_interactive=%s\n" "$(dumpsys power 2>/dev/null | sed -n "s/^[[:space:]]*mInteractive=//p" | head -1)"
printf "power_wakefulness=%s\n" "$(dumpsys power 2>/dev/null | sed -n "s/^[[:space:]]*mWakefulness=//p" | head -1)"
printf "deviceidle_deep=%s\n" "$(cmd deviceidle get deep 2>/dev/null)"
printf "deviceidle_light=%s\n" "$(cmd deviceidle get light 2>/dev/null)"
printf "wifi_status_begin\n"
cmd wifi status 2>/dev/null | head -80
printf "wifi_status_end\n"
'

run_device device_ip6_addr_wlan0.txt 'ip -6 addr show dev wlan0'
run_device device_ip6_addr_wlan0_oneline.txt 'ip -6 -o addr show dev wlan0'
run_device device_ip6_route.txt 'ip -6 route show'
run_device device_ip6_route_table_all.txt 'ip -6 route show table all'
run_device device_ip6_neigh.txt 'ip -6 neigh show dev wlan0'
run_device device_connectivity.txt 'cmd connectivity dump 2>/dev/null | grep -E "NetworkAgentInfo|LinkProperties|Routes:|DnsAddresses|InterfaceName|Validated|Captive|IPv6|wlan" | head -240'
run_device device_ping6_probe.txt "timeout ${timeout_seconds} sh -c 'ping6 -c ${ping_count} ${probe_host} || ping -6 -c ${ping_count} ${probe_host}'"
run_device device_curl6_probe.txt "timeout ${timeout_seconds} curl -6 -I --connect-timeout ${timeout_seconds} --max-time ${timeout_seconds} ${probe_url}"
cat >"$output_dir/device_dmesg_wifi_tail.txt" <<'EOF'
skipped=nonroot_helper_does_not_read_dmesg
reason=reading_dmesg_from_nonroot_shell_creates_shell_syslog_read_AVC_noise
EOF

run_host host_ip6_addr.txt ip -6 addr show
run_host host_ip6_route.txt ip -6 route show
run_host host_ip6_neigh.txt ip -6 neigh show
run_host host_ping6_probe.txt timeout "$timeout_seconds" ping -6 -c "$ping_count" "$probe_host"
run_host host_curl6_probe.txt timeout "$timeout_seconds" curl -6 -I --connect-timeout "$timeout_seconds" --max-time "$timeout_seconds" "$probe_url"

tb_gua="$(
  awk '
    /inet6/ && /scope global/ {
      split($4, parts, "/")
      if (parts[1] !~ /^fd/ && parts[1] !~ /^fc/) {
        print parts[1]
        exit
      }
    }
  ' "$output_dir/device_ip6_addr_wlan0_oneline.txt" 2>/dev/null || true
)"

if [[ -n "$tb_gua" ]]; then
  run_host host_ping6_tb_gua.txt timeout "$timeout_seconds" ping -6 -c "$ping_count" "$tb_gua"
  run_host host_neighbor_tb_gua.txt sh -c "ip -6 neigh show | grep -F '$tb_gua' || true"
else
  : >"$output_dir/host_ping6_tb_gua.txt"
  : >"$output_dir/host_neighbor_tb_gua.txt"
fi

tb_gua_present=0
[[ -n "$tb_gua" ]] && tb_gua_present=1

tb_default_route_present=0
if has_nonempty_match '^default[[:space:]]' "$output_dir/device_ip6_route.txt" ||
   has_nonempty_match '^default[[:space:]]' "$output_dir/device_ip6_route_table_all.txt"; then
  tb_default_route_present=1
fi

device_ping6_status=fail
if has_nonempty_match ' 0% packet loss| 0\.0% packet loss' "$output_dir/device_ping6_probe.txt"; then
  device_ping6_status=pass
fi

device_curl6_status=fail
if has_nonempty_match 'HTTP/[0-9.]+[[:space:]]+(204|200|301|302)' "$output_dir/device_curl6_probe.txt"; then
  device_curl6_status=pass
fi

host_ping6_tb_status=not_run
if [[ -n "$tb_gua" ]]; then
  host_ping6_tb_status=fail
  if has_nonempty_match ' 0% packet loss| 0\.0% packet loss' "$output_dir/host_ping6_tb_gua.txt"; then
    host_ping6_tb_status=pass
  fi
fi

host_neighbor_state="missing"
if [[ -s "$output_dir/host_neighbor_tb_gua.txt" ]]; then
  host_neighbor_state="$(awk '{ print $NF; exit }' "$output_dir/host_neighbor_tb_gua.txt")"
fi

host_ipv6_status=fail
if has_nonempty_match ' 0% packet loss| 0\.0% packet loss' "$output_dir/host_ping6_probe.txt" ||
   has_nonempty_match 'HTTP/[0-9.]+[[:space:]]+(204|200|301|302)' "$output_dir/host_curl6_probe.txt"; then
  host_ipv6_status=pass
fi

classification="wifi_ipv6_ndp_snapshot_collected"
if (( tb_gua_present == 0 )); then
  classification="wifi_ipv6_ndp_no_global_ipv6_on_tb321fu"
elif (( tb_default_route_present == 0 )); then
  classification="wifi_ipv6_ndp_no_default_route_on_tb321fu"
elif [[ "$host_ipv6_status" != "pass" ]]; then
  classification="wifi_ipv6_ndp_host_ipv6_unavailable"
elif [[ "$host_ipv6_status" == "pass" &&
        ( "$device_ping6_status" != "pass" || "$device_curl6_status" != "pass" ||
          "$host_ping6_tb_status" != "pass" || "$host_neighbor_state" == "FAILED" ) ]]; then
  classification="wifi_ipv6_ndp_stale_reachability_suspect"
elif [[ "$device_ping6_status" == "pass" && "$device_curl6_status" == "pass" &&
        "$host_ping6_tb_status" == "pass" ]]; then
  classification="wifi_ipv6_ndp_positive"
fi

cat >"$output_dir/summary.env" <<EOF
classification=$classification
serial=$serial
probe_host=$probe_host
probe_url=$probe_url
planned_wifi_reconnect=none
planned_route_change=none
planned_root=none
planned_physical_operations=none
tb_gua=$tb_gua
tb_gua_present=$tb_gua_present
tb_default_route_present=$tb_default_route_present
device_ping6_status=$device_ping6_status
device_curl6_status=$device_curl6_status
host_ipv6_status=$host_ipv6_status
host_ping6_tb_status=$host_ping6_tb_status
host_neighbor_state=$host_neighbor_state
device_boot_completed=$(kv boot_completed "$output_dir/device_state.txt")
device_slot=$(kv slot "$output_dir/device_state.txt")
device_uid=$(kv uid "$output_dir/device_state.txt")
device_boot_id=$(kv boot_id "$output_dir/device_state.txt")
device_power_interactive=$(kv power_interactive "$output_dir/device_state.txt")
device_power_wakefulness=$(kv power_wakefulness "$output_dir/device_state.txt")
deviceidle_deep=$(kv deviceidle_deep "$output_dir/device_state.txt")
deviceidle_light=$(kv deviceidle_light "$output_dir/device_state.txt")
EOF

printf '%s\n' "$output_dir"
cat "$output_dir/summary.env"
