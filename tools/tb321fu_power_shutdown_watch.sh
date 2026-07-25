#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_power_shutdown_watch.sh watch [options]
  tb321fu_power_shutdown_watch.sh post-reboot [options]
  tb321fu_power_shutdown_watch.sh root-snapshot [options]

Scenarios:
  watch
      Start host-side logcat and machine-state sampling while the human uses
      the Android power menu shutdown path. The script does not issue shutdown.

  post-reboot
      Collect a read-only after-recovery snapshot after the human brings the
      device back with a forced reboot / 3-button sequence.

  root-snapshot
      Temporarily restart adbd as root, collect pstore/dmesg/boot-reason and
      USB/power sysfs evidence, then restart adbd as non-root and verify the
      device returned to shell uid 2000. This is intended immediately after a
      reproduced shutdown/Port0-power return. With --bluetooth-focus it also
      collects bounded Bluetooth/HCI process stacks and btsnooz files. It does
      not reboot or flash.

Options:
  --serial SERIAL              Default: HA2C5K1V.
  --artifact-dir DIR           Output directory.
  --watch-seconds N            Default for watch: 420.
  --sample-interval N          Default for watch: 1.
  --bluetooth-focus            Add Bluetooth/HCI process state to watch samples.
  --dry-run                    Print planned actions without using adb.
  -h, --help

This helper is for the M9.045 power-menu shutdown failure investigation. It
does not build, flash, reboot, press keys, issue poweroff, clear logcat, wipe
data, modify metadata, or touch slot-B Recovery. Only root-snapshot toggles
adbd root, and it toggles back to non-root before exiting.
USAGE
}

if [[ $# -lt 1 ]]; then
  usage >&2
  exit 2
fi

scenario="$1"
shift

case "${scenario}" in
  watch|post-reboot|root-snapshot) ;;
  -h|--help|help)
    usage
    exit 0
    ;;
  *)
    echo "unknown scenario: ${scenario}" >&2
    usage >&2
    exit 2
    ;;
esac

serial="HA2C5K1V"
artifact_dir=""
watch_seconds="420"
sample_interval="1"
bluetooth_focus=0
dry_run=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --artifact-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    --watch-seconds)
      watch_seconds="${2:?missing value for --watch-seconds}"
      shift 2
      ;;
    --sample-interval)
      sample_interval="${2:?missing value for --sample-interval}"
      shift 2
      ;;
    --bluetooth-focus)
      bluetooth_focus=1
      shift
      ;;
    --dry-run)
      dry_run=1
      shift
      ;;
    -h|--help|help)
      usage
      exit 0
      ;;
    *)
      echo "unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

for value_name in watch_seconds sample_interval; do
  value="${!value_name}"
  if ! [[ "${value}" =~ ^[1-9][0-9]*$ ]]; then
    echo "--${value_name//_/-} must be a positive integer" >&2
    exit 2
  fi
done

if [[ -z "${artifact_dir}" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/power_shutdown_${scenario}_$(date +%Y%m%d_%H%M%S)"
fi

adb_cmd=(adb -s "${serial}")

if (( dry_run )); then
  planned_actions="read_only_adb_state_sampling,host_logcat_stream,pre_or_post_snapshot,classification"
  device_mutation="none"
  root_toggle="none"
  if [[ "${scenario}" == "root-snapshot" ]]; then
    planned_actions="temporary_adbd_root,bounded_power_and_process_snapshot,adbd_unroot,uid_verification"
    device_mutation="temporary_adbd_root_then_unroot"
    root_toggle="temporary_then_verified_non_root"
  fi
  cat <<EOF
dry_run=1
scenario=${scenario}
serial=${serial}
artifact_dir=${artifact_dir}
watch_seconds=${watch_seconds}
sample_interval=${sample_interval}
planned_actions=${planned_actions}
bluetooth_focus=${bluetooth_focus}
device_mutation=${device_mutation}
shutdown_command=none
power_key_input=none
reboot=none
flash=none
root_toggle=${root_toggle}
logcat_clear=none
slot_b_recovery=untouched
EOF
  exit 0
fi

mkdir -p "${artifact_dir}"

adb_state() {
  "${adb_cmd[@]}" get-state 2>/dev/null || true
}

adb_shell() {
  timeout 10s "${adb_cmd[@]}" shell "$@" 2>/dev/null | tr -d '\r' || true
}

capture_state_snapshot() {
  local out="$1"
  {
    printf '# %s\n' "$(basename "${out}")"
    printf '# %s\n\n' "$(date -Is)"
    printf 'adb_state=%s\n' "$(adb_state)"
    printf 'id=%s\n' "$(adb_shell id)"
    printf 'boot_id=%s\n' "$(adb_shell cat /proc/sys/kernel/random/boot_id)"
    printf 'uptime=%s\n' "$(adb_shell cat /proc/uptime)"
    printf 'sys_boot_completed=%s\n' "$(adb_shell getprop sys.boot_completed)"
    printf 'slot=%s\n' "$(adb_shell getprop ro.boot.slot_suffix)"
    printf 'adb_root=%s\n' "$(adb_shell getprop service.adb.root)"
    printf 'boot_reason=%s\n' "$(adb_shell getprop ro.boot.bootreason)"
    printf 'sys_boot_reason=%s\n' "$(adb_shell getprop sys.boot.reason)"
    printf 'init_svc_adbd=%s\n' "$(adb_shell getprop init.svc.adbd)"
    if (( bluetooth_focus )); then
      printf 'bluetooth_on=%s\n' "$(adb_shell settings get global bluetooth_on)"
      printf 'bluetooth_pid=%s\n' "$(adb_shell pidof com.android.bluetooth)"
      printf 'hci_pid=%s\n' \
        "$(adb_shell pidof android.hardware.bluetooth@1.1-service-qti)"
    fi
    printf 'thermal_status=%s\n' "$(adb_shell dumpsys thermalservice 2>/dev/null | sed -n 's/.*mStatus: //p' | head -n 1)"
    printf 'battery_snapshot_begin\n'
    adb_shell dumpsys battery
    printf 'battery_snapshot_end\n'
    printf 'power_snapshot_begin\n'
    adb_shell dumpsys power
    printf 'power_snapshot_end\n'
    printf 'display_snapshot_begin\n'
    adb_shell dumpsys display
    printf 'display_snapshot_end\n'
  } > "${out}" 2>&1 || true
}

capture_post_reboot() {
  capture_state_snapshot "${artifact_dir}/post_reboot_state.txt"
  "${adb_cmd[@]}" shell 'logcat -d -b all -t 20000' \
    > "${artifact_dir}/post_reboot_logcat_tail.txt" 2>&1 || true
  "${adb_cmd[@]}" shell 'ls -l /sys/fs/pstore; for f in /sys/fs/pstore/*; do echo "--- $f"; cat "$f" 2>/dev/null | head -c 1048576; echo; done' \
    > "${artifact_dir}/post_reboot_pstore.txt" 2>&1 || true
  "${adb_cmd[@]}" shell 'dmesg | tail -n 1000' \
    > "${artifact_dir}/post_reboot_dmesg_tail.txt" 2>&1 || true
}

write_hashes() {
  find "${artifact_dir}" -type f ! -name sha256.txt -print0 | sort -z | \
    xargs -0 sha256sum > "${artifact_dir}/sha256.txt"
}

if [[ "${scenario}" == "post-reboot" ]]; then
  capture_post_reboot
  boot_id="$(awk -F= '$1 == "boot_id" { print $2; exit }' "${artifact_dir}/post_reboot_state.txt" 2>/dev/null || true)"
  {
    printf 'timestamp=%s\n' "$(date -Is)"
    printf 'classification=power_shutdown_post_reboot_snapshot_collected\n'
    printf 'artifact_dir=%s\n' "${artifact_dir}"
    printf 'serial=%s\n' "${serial}"
    printf 'adb_state=%s\n' "$(adb_state)"
    printf 'post_reboot_boot_id=%s\n' "${boot_id:-missing}"
    printf 'device_operation=scoped_adb_readonly_post_reboot_collect_no_root_no_reboot_no_logcat_clear\n'
  } | tee "${artifact_dir}/summary.env"
  write_hashes
  exit 0
fi

capture_root_snapshot() {
  {
    printf 'timestamp=%s\n' "$(date -Is)"
    printf 'adb_state=%s\n' "$(adb_state)"
    adb_shell 'id; getprop sys.boot_completed; getprop ro.boot.slot_suffix; getprop service.adb.root; getprop ro.boot.bootreason; getprop sys.boot.reason'
  } > "${artifact_dir}/root_state.txt" 2>&1 || true

  "${adb_cmd[@]}" shell 'ls -la /sys/fs/pstore; for f in /sys/fs/pstore/*; do echo "--- $f"; cat "$f" 2>/dev/null | head -c 2097152; echo; done' \
    > "${artifact_dir}/pstore.txt" 2>&1 || true
  "${adb_cmd[@]}" shell 'dmesg -T | tail -n 2500' \
    > "${artifact_dir}/dmesg_tail_T.txt" 2>&1 || true
  "${adb_cmd[@]}" shell 'dmesg | tail -n 2500' \
    > "${artifact_dir}/dmesg_tail_raw.txt" 2>&1 || true
  "${adb_cmd[@]}" shell 'logcat -d -b all -t 30000' \
    > "${artifact_dir}/logcat_tail_all.txt" 2>&1 || true
  "${adb_cmd[@]}" shell 'getprop | sort' \
    > "${artifact_dir}/getprop.txt" 2>&1 || true
  "${adb_cmd[@]}" shell 'for d in /sys/class/power_supply/*; do echo "--- $d"; for f in "$d"/*; do [ -d "$f" ] && continue; printf "%s=" "$(basename "$f")"; cat "$f" 2>/dev/null; done; done' \
    > "${artifact_dir}/power_supply.txt" 2>&1 || true
  "${adb_cmd[@]}" shell 'for d in /sys/class/typec/* /sys/class/usb_role/* /sys/class/udc/*; do [ -e "$d" ] || continue; echo "--- $d"; for f in "$d"/*; do [ -d "$f" ] && continue; printf "%s=" "$(basename "$f")"; cat "$f" 2>/dev/null; done; done' \
    > "${artifact_dir}/usb_typec_role.txt" 2>&1 || true
  "${adb_cmd[@]}" shell 'cat /proc/cmdline; echo; cat /proc/last_kmsg 2>/dev/null | tail -n 1000' \
    > "${artifact_dir}/proc_boot_lastkmsg.txt" 2>&1 || true

  if (( bluetooth_focus )); then
    "${adb_cmd[@]}" shell '
      hci=$(pidof android.hardware.bluetooth@1.1-service-qti 2>/dev/null || true)
      bt=$(pidof com.android.bluetooth 2>/dev/null || true)
      printf "hci_pid=%s\nbluetooth_pid=%s\n" "${hci:-missing}" "${bt:-missing}"
      for pid in "$hci" "$bt"; do
        [ -n "$pid" ] || continue
        echo "=== /proc/$pid/status ==="
        cat "/proc/$pid/status" 2>/dev/null
        echo "=== /proc/$pid/wchan ==="
        cat "/proc/$pid/wchan" 2>/dev/null
        echo
        echo "=== /proc/$pid/stack ==="
        cat "/proc/$pid/stack" 2>/dev/null
        echo "=== /proc/$pid/syscall ==="
        cat "/proc/$pid/syscall" 2>/dev/null
      done
    ' > "${artifact_dir}/bluetooth_main_proc.txt" 2>&1 || true

    "${adb_cmd[@]}" shell '
      hci=$(pidof android.hardware.bluetooth@1.1-service-qti 2>/dev/null || true)
      [ -n "$hci" ] || exit 0
      for task in /proc/$hci/task/*; do
        tid=${task##*/}
        echo "=== $task ==="
        sed -n "/^Name:/p;/^State:/p;/^Pid:/p" "$task/status" 2>/dev/null
        printf "wchan="
        cat "$task/wchan" 2>/dev/null
        echo
        cat "$task/stack" 2>/dev/null
      done
    ' > "${artifact_dir}/hci_all_thread_stacks.txt" 2>&1 || true

    "${adb_cmd[@]}" shell '
      bt=$(pidof com.android.bluetooth 2>/dev/null || true)
      [ -n "$bt" ] || exit 0
      for task in /proc/$bt/task/*; do
        tid=${task##*/}
        echo "=== $task ==="
        sed -n "/^Name:/p;/^State:/p;/^Pid:/p" "$task/status" 2>/dev/null
        printf "wchan="
        cat "$task/wchan" 2>/dev/null
        echo
        cat "$task/stack" 2>/dev/null
      done
    ' > "${artifact_dir}/bluetooth_all_thread_stacks.txt" 2>&1 || true

    timeout 20s "${adb_cmd[@]}" shell '
      hci=$(pidof android.hardware.bluetooth@1.1-service-qti 2>/dev/null || true)
      [ -n "$hci" ] && debuggerd -b "$hci"
    ' > "${artifact_dir}/debuggerd_hci.txt" 2>&1 || true
    timeout 20s "${adb_cmd[@]}" shell '
      bt=$(pidof com.android.bluetooth 2>/dev/null || true)
      [ -n "$bt" ] && debuggerd -b "$bt"
    ' > "${artifact_dir}/debuggerd_bluetooth.txt" 2>&1 || true

    "${adb_cmd[@]}" shell 'ls -l /data/misc/bluetooth/logs 2>/dev/null' \
      > "${artifact_dir}/bluetooth_log_files.txt" 2>&1 || true
    "${adb_cmd[@]}" pull /data/misc/bluetooth/logs/btsnooz_hci.log \
      "${artifact_dir}/btsnooz_hci.log" > "${artifact_dir}/btsnooz_pull.txt" 2>&1 || true
    "${adb_cmd[@]}" pull /data/misc/bluetooth/logs/btsnooz_hci.log.last \
      "${artifact_dir}/btsnooz_hci.log.last" >> "${artifact_dir}/btsnooz_pull.txt" 2>&1 || true
  fi
}

if [[ "${scenario}" == "root-snapshot" ]]; then
  capture_state_snapshot "${artifact_dir}/pre_root_state.txt"
  "${adb_cmd[@]}" root > "${artifact_dir}/adb_root_stdout.txt" 2> "${artifact_dir}/adb_root_stderr.txt" || true
  "${adb_cmd[@]}" wait-for-device
  sleep 2
  capture_root_snapshot
  "${adb_cmd[@]}" unroot > "${artifact_dir}/adb_unroot_stdout.txt" 2> "${artifact_dir}/adb_unroot_stderr.txt" || true
  "${adb_cmd[@]}" wait-for-device
  sleep 2
  capture_state_snapshot "${artifact_dir}/post_unroot_state.txt"

  post_uid="$(sed -n 's/^id=uid=\([0-9][0-9]*\).*/\1/p' "${artifact_dir}/post_unroot_state.txt" | tail -n 1)"
  post_boot_completed="$(awk -F= '$1 == "sys_boot_completed" { print $2; exit }' "${artifact_dir}/post_unroot_state.txt" 2>/dev/null || true)"
  post_slot="$(awk -F= '$1 == "slot" { print $2; exit }' "${artifact_dir}/post_unroot_state.txt" 2>/dev/null || true)"
  root_boot_reason="$(awk -F'[][]' '$2 == "ro.boot.bootreason" { print $4; exit }' "${artifact_dir}/getprop.txt" 2>/dev/null || true)"
  pstore_files="$(grep -c '^--- /sys/fs/pstore/' "${artifact_dir}/pstore.txt" 2>/dev/null || true)"
  console_ramoops_files="$(grep -c '^--- /sys/fs/pstore/console-ramoops' "${artifact_dir}/pstore.txt" 2>/dev/null || true)"
  panic_signal_count="$(
    grep -a -Eic 'Kernel panic|kernel panic|watchdog bite|reboot: Restarting system|Oops:|Call trace:' \
      "${artifact_dir}/pstore.txt" "${artifact_dir}/dmesg_tail_raw.txt" 2>/dev/null ||
      true
  )"
  panic_signal_count="$(awk -F: '{ total += $2 } END { print total + 0 }' <<<"${panic_signal_count}")"

  {
    printf 'timestamp=%s\n' "$(date -Is)"
    printf 'classification=power_shutdown_root_snapshot_collected\n'
    printf 'artifact_dir=%s\n' "${artifact_dir}"
    printf 'serial=%s\n' "${serial}"
    printf 'root_boot_reason=%s\n' "${root_boot_reason:-missing}"
    printf 'pstore_file_count=%s\n' "${pstore_files:-0}"
    printf 'console_ramoops_file_count=%s\n' "${console_ramoops_files:-0}"
    printf 'panic_signal_count=%s\n' "${panic_signal_count:-0}"
    printf 'bluetooth_focus=%s\n' "${bluetooth_focus}"
    printf 'post_unroot_uid=%s\n' "${post_uid:-missing}"
    printf 'post_unroot_boot_completed=%s\n' "${post_boot_completed:-missing}"
    printf 'post_unroot_slot=%s\n' "${post_slot:-missing}"
    printf 'device_operation=scoped_adb_root_snapshot_then_unroot_no_reboot_no_flash_no_logcat_clear\n'
  } | tee "${artifact_dir}/summary.env"
  write_hashes
  exit 0
fi

pre_state="${artifact_dir}/pre_shutdown_state.txt"
timeline="${artifact_dir}/shutdown_watch_timeline.tsv"
summary="${artifact_dir}/summary.env"
logcat_stream="${artifact_dir}/shutdown_logcat_stream_threadtime.txt"
logcat_stderr="${artifact_dir}/shutdown_logcat_stream_stderr.txt"

capture_state_snapshot "${pre_state}"
initial_boot_id="$(awk -F= '$1 == "boot_id" { print $2; exit }' "${pre_state}" 2>/dev/null || true)"

timeout "${watch_seconds}s" "${adb_cmd[@]}" logcat -b all -v threadtime \
  > "${logcat_stream}" 2> "${logcat_stderr}" &
logcat_pid="$!"
trap 'kill "${logcat_pid}" 2>/dev/null || true' EXIT

{
  printf 'sample\tiso_time\tadb_state\tboot_id\tuptime_seconds\tsys_boot_completed\tslot\twakefulness\tdisplay_state\tpowerctl'
  if (( bluetooth_focus )); then
    printf '\tbluetooth_on\tbluetooth_pid\tbluetooth_state\thci_pid\thci_state'
  fi
  printf '\n'
} > "${timeline}"

adb_seen=0
adb_lost=0
adb_returned=0
boot_id_changed=0
black_screen_adb_alive=0
bluetooth_hci_d_state_samples=0
last_state="none"

for sample in $(seq 0 "${watch_seconds}"); do
  state="$(adb_state)"
  boot_id=""
  uptime_seconds=""
  boot_completed=""
  slot=""
  wakefulness=""
  display_state=""
  powerctl=""
  bluetooth_on=""
  bluetooth_pid=""
  bluetooth_state=""
  hci_pid=""
  hci_state=""
  if [[ "${state}" == "device" ]]; then
    if (( adb_seen == 1 && adb_lost == 1 )); then
      adb_returned=1
    fi
    adb_seen=1
    boot_id="$(adb_shell cat /proc/sys/kernel/random/boot_id | tail -n 1)"
    uptime_seconds="$(adb_shell 'cut -d" " -f1 /proc/uptime' | tail -n 1)"
    boot_completed="$(adb_shell getprop sys.boot_completed | tail -n 1)"
    slot="$(adb_shell getprop ro.boot.slot_suffix | tail -n 1)"
    wakefulness="$(adb_shell 'dumpsys power 2>/dev/null | sed -n "s/.*mWakefulness=\([^[:space:]]*\).*/\1/p" | head -n 1' | tail -n 1)"
    display_state="$(adb_shell 'dumpsys display 2>/dev/null | sed -n "s/.*mState=\([^,[:space:]]*\).*/\1/p" | head -n 1' | tail -n 1)"
    powerctl="$(adb_shell getprop sys.powerctl | tail -n 1)"
    if (( bluetooth_focus )); then
      bluetooth_on="$(adb_shell settings get global bluetooth_on | tail -n 1)"
      process_snapshot="$(adb_shell '
        bt=$(pidof com.android.bluetooth 2>/dev/null || true)
        hci=$(pidof android.hardware.bluetooth@1.1-service-qti 2>/dev/null || true)
        bt_state=none
        hci_state=none
        [ -n "$bt" ] && bt_state=$(sed -n "s/^State:[[:space:]]*\\([^[:space:]]*\\).*/\\1/p" "/proc/$bt/status" 2>/dev/null | head -n 1)
        [ -n "$hci" ] && hci_state=$(sed -n "s/^State:[[:space:]]*\\([^[:space:]]*\\).*/\\1/p" "/proc/$hci/status" 2>/dev/null | head -n 1)
        printf "%s|%s|%s|%s\\n" "$bt" "${bt_state:-none}" "$hci" "${hci_state:-none}"
      ' | tail -n 1)"
      IFS='|' read -r bluetooth_pid bluetooth_state hci_pid hci_state <<<"${process_snapshot}"
      if [[ "${hci_state}" == "D" ]]; then
        bluetooth_hci_d_state_samples=$((bluetooth_hci_d_state_samples + 1))
      fi
    fi
    if [[ -n "${initial_boot_id}" && -n "${boot_id}" && "${boot_id}" != "${initial_boot_id}" ]]; then
      boot_id_changed=1
    fi
    if [[ "${display_state}" == "OFF" || "${wakefulness}" == "Asleep" ]]; then
      black_screen_adb_alive=1
    fi
  elif (( adb_seen == 1 )); then
    adb_lost=1
  fi
  last_state="${state:-none}"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s' \
    "${sample}" "$(date -Is)" "${state:-none}" "${boot_id:-none}" \
    "${uptime_seconds:-none}" "${boot_completed:-none}" "${slot:-none}" \
    "${wakefulness:-none}" "${display_state:-none}" "${powerctl:-none}" \
    >> "${timeline}"
  if (( bluetooth_focus )); then
    printf '\t%s\t%s\t%s\t%s\t%s' \
      "${bluetooth_on:-none}" "${bluetooth_pid:-none}" "${bluetooth_state:-none}" \
      "${hci_pid:-none}" "${hci_state:-none}" >> "${timeline}"
  fi
  printf '\n' >> "${timeline}"
  sleep "${sample_interval}"
done

kill "${logcat_pid}" 2>/dev/null || true
wait "${logcat_pid}" 2>/dev/null || true
trap - EXIT

capture_state_snapshot "${artifact_dir}/end_watch_state.txt"
if [[ "$(adb_state)" == "device" ]]; then
  capture_post_reboot
fi

classification="power_shutdown_watch_no_shutdown_observed"
if (( boot_id_changed == 1 )); then
  classification="power_shutdown_watch_boot_id_changed_reboot_observed"
elif (( adb_lost == 1 && adb_returned == 0 )); then
  classification="power_shutdown_watch_adb_lost_no_return_within_window"
elif (( adb_lost == 1 && adb_returned == 1 )); then
  classification="power_shutdown_watch_adb_lost_then_returned_same_or_unknown_boot"
elif (( black_screen_adb_alive == 1 )); then
  classification="power_shutdown_watch_screenoff_or_asleep_adb_alive"
fi

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'classification=%s\n' "${classification}"
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'serial=%s\n' "${serial}"
  printf 'watch_seconds=%s\n' "${watch_seconds}"
  printf 'sample_interval=%s\n' "${sample_interval}"
  printf 'initial_boot_id=%s\n' "${initial_boot_id:-missing}"
  printf 'adb_seen=%s\n' "${adb_seen}"
  printf 'adb_lost=%s\n' "${adb_lost}"
  printf 'adb_returned=%s\n' "${adb_returned}"
  printf 'boot_id_changed=%s\n' "${boot_id_changed}"
  printf 'black_screen_adb_alive=%s\n' "${black_screen_adb_alive}"
  printf 'bluetooth_focus=%s\n' "${bluetooth_focus}"
  printf 'bluetooth_hci_d_state_samples=%s\n' "${bluetooth_hci_d_state_samples}"
  printf 'last_adb_state=%s\n' "${last_state}"
  printf 'timeline=%s\n' "${timeline}"
  printf 'logcat_stream=%s\n' "${logcat_stream}"
  printf 'device_operation=scoped_adb_readonly_watch_no_shutdown_command_no_keyevent_no_root_no_reboot_no_logcat_clear\n'
  printf 'next_if_forced_reboot_needed=%s\n' \
    "run ${0} post-reboot --serial ${serial} --artifact-dir ${artifact_dir}/post_forced_reboot"
} | tee "${summary}"

write_hashes
