#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  tb321fu_nonroot_app_gate_session.sh begin  [options]
  tb321fu_nonroot_app_gate_session.sh finish [options]
  tb321fu_nonroot_app_gate_session.sh abort  [options]

Options:
  --serial SERIAL              default: HA2C5K1V
  --artifact-dir DIR           default: timestamped M8.453 artifact dir
  --watch-seconds N            media/audio watch seconds during finish
  --drminfo-launch             launch DRM Info during finish collector
  --allow-wifi-root-toggle     allow adb root/unroot over TCP transport

Flow:
  begin   captures initial state, runs adb unroot, leaves the device non-root
          for human Play/Prime/DRM app operation.
  finish  collects Play/Widevine/media/DRM evidence and restores adb root.
  abort   restores adb root without collecting the app gate.
EOF
}

action="${1:-}"
if [ -n "${action}" ]; then
  shift
fi

serial="HA2C5K1V"
artifact_dir="/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m8453_nonroot_app_gate_session_$(date +%Y%m%d_%H%M%S)"
watch_seconds="0"
drminfo_launch="0"
allow_wifi_root_toggle="0"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --serial)
      serial="$2"
      shift 2
      ;;
    --artifact-dir)
      artifact_dir="$2"
      shift 2
      ;;
    --watch-seconds)
      watch_seconds="$2"
      shift 2
      ;;
    --drminfo-launch)
      drminfo_launch="1"
      shift
      ;;
    --allow-wifi-root-toggle)
      allow_wifi_root_toggle="1"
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

adb_cmd() {
  adb -s "${serial}" "$@"
}

adb_shell() {
  adb_cmd shell "$@" | tr -d '\r'
}

maybe_connect_tcp() {
  case "${serial}" in
    *:*)
      adb connect "${serial}" >/dev/null 2>&1 || true
      ;;
  esac
}

wait_for_device() {
  local timeout="${1:-60}"
  local deadline=$((SECONDS + timeout))
  while [ "${SECONDS}" -lt "${deadline}" ]; do
    maybe_connect_tcp
    if [ "$(adb_cmd get-state 2>/dev/null || true)" = "device" ]; then
      return 0
    fi
    sleep 2
  done
  return 1
}

refuse_wifi_root_toggle_if_needed() {
  if [[ "${serial}" == *:* ]] && [ "${allow_wifi_root_toggle}" != "1" ]; then
    {
      printf 'Refusing adb root/unroot toggle over TCP transport by default.\n'
      printf 'serial=%s\n' "${serial}"
      printf 'Reason: adbd restarts during root toggles and can drop Wi-Fi ADB with no wired fallback.\n'
      printf 'Use wired serial HA2C5K1V, or pass --allow-wifi-root-toggle when TCP transport loss is acceptable.\n'
    } | tee "${artifact_dir}/refused_wifi_root_toggle.txt"
    exit 3
  fi
}

capture_shell() {
  local name="$1"
  shift
  {
    printf '# %s\n' "${name}"
    printf '# %s\n\n' "$(date -Is)"
    adb_shell "$@" 2>&1 || true
  } > "${artifact_dir}/${name}.txt"
}

capture_state() {
  local prefix="$1"
  capture_shell "${prefix}_state" '
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "verifiedbootstate=%s\n" "$(getprop ro.boot.verifiedbootstate)"
printf "service.adb.root=%s\n" "$(getprop service.adb.root)"
printf "service.adb.tcp.port=%s\n" "$(getprop service.adb.tcp.port)"
printf "sys.usb.config=%s\n" "$(getprop sys.usb.config)"
id
'
}

restore_root_best_effort() {
  {
    printf '# adb root restore\n'
    printf '# %s\n' "$(date -Is)"
    adb_cmd root 2>&1 || true
    sleep 2
    wait_for_device 60 || true
    printf '\n# post-root state\n'
    adb_shell 'printf "service.adb.root=%s\n" "$(getprop service.adb.root)"; id' 2>&1 || true
    printf '\n# display trace cleanup\n'
    adb_shell 'setprop debug.display.tb321fu_buffer_trace 0; setprop debug.display.tb321fu_prepare_trace 0; setprop debug.display.tb321fu_force_split_trace 0; printf "debug.display.tb321fu_buffer_trace=%s\n" "$(getprop debug.display.tb321fu_buffer_trace)"; printf "debug.display.tb321fu_prepare_trace=%s\n" "$(getprop debug.display.tb321fu_prepare_trace)"; printf "debug.display.tb321fu_force_split_trace=%s\n" "$(getprop debug.display.tb321fu_force_split_trace)"' 2>&1 || true
  } > "${artifact_dir}/restore_adb_root.txt" 2>&1 || true
}

mkdir -p "${artifact_dir}"

case "${action}" in
  begin)
    refuse_wifi_root_toggle_if_needed
    wait_for_device 60
    {
      printf 'action=begin\n'
      printf 'serial=%s\n' "${serial}"
      printf 'artifact_dir=%s\n' "${artifact_dir}"
      printf 'date=%s\n' "$(date -Is)"
    } > "${artifact_dir}/session_context.txt"
    capture_state "initial"
    {
      printf '# adb unroot\n'
      printf '# %s\n' "$(date -Is)"
      adb_cmd unroot 2>&1 || true
    } > "${artifact_dir}/adb_unroot.txt" 2>&1
    sleep 2
    wait_for_device 60
    capture_state "nonroot"
    {
      printf 'artifact_dir=%s\n' "${artifact_dir}"
      printf 'serial=%s\n' "${serial}"
      printf 'state=nonroot_ready_for_human_app_operation\n'
      printf 'next=run finish with the same --artifact-dir after the human/app operation\n'
      printf '\n## nonroot state\n'
      cat "${artifact_dir}/nonroot_state.txt" 2>/dev/null || true
    } > "${artifact_dir}/begin_summary.txt"
    cat "${artifact_dir}/begin_summary.txt"
    ;;

  finish)
    wait_for_device 60
    capture_state "pre_finish"
    collector_args=(
      "${script_dir}/tb321fu_collect_nonroot_app_gates.sh"
      --serial "${serial}"
      --artifact-dir "${artifact_dir}/finish_collect"
      --watch-seconds "${watch_seconds}"
      --already-nonroot
      --no-restore-root
    )
    if [ "${drminfo_launch}" = "1" ]; then
      collector_args+=(--drminfo-launch)
    fi
    if [ "${allow_wifi_root_toggle}" = "1" ]; then
      collector_args+=(--allow-wifi-root-toggle)
    fi
    set +e
    "${collector_args[@]}" > "${artifact_dir}/finish_collect_stdout.txt" 2> "${artifact_dir}/finish_collect_stderr.txt"
    rc="$?"
    set -e
    restore_root_best_effort
    {
      printf 'artifact_dir=%s\n' "${artifact_dir}"
      printf 'serial=%s\n' "${serial}"
      printf 'finish_collect_rc=%s\n' "${rc}"
      printf '\n## pre-finish state\n'
      cat "${artifact_dir}/pre_finish_state.txt" 2>/dev/null || true
      printf '\n## finish collector tail\n'
      tail -n 240 "${artifact_dir}/finish_collect_stdout.txt" 2>/dev/null || true
      printf '\n## root restore\n'
      cat "${artifact_dir}/restore_adb_root.txt" 2>/dev/null || true
    } > "${artifact_dir}/finish_summary.txt"
    cat "${artifact_dir}/finish_summary.txt"
    exit "${rc}"
    ;;

  abort)
    wait_for_device 60 || true
    restore_root_best_effort
    {
      printf 'artifact_dir=%s\n' "${artifact_dir}"
      printf 'serial=%s\n' "${serial}"
      printf 'state=aborted_and_root_restore_attempted\n'
      cat "${artifact_dir}/restore_adb_root.txt" 2>/dev/null || true
    } > "${artifact_dir}/abort_summary.txt"
    cat "${artifact_dir}/abort_summary.txt"
    ;;

  ""|-h|--help|help)
    usage
    ;;

  *)
    echo "unknown action: ${action}" >&2
    usage >&2
    exit 2
    ;;
esac
