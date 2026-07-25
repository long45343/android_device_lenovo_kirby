#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: tb321fu_prime_foreground_guard.sh [options]

Checks whether Prime Video PlayerActivity is still foreground/fullscreen enough
for a clean Prime/Widevine display capture. This is read-only.

Options:
  --serial SERIAL          default: HA2C5K1V
  --artifact-dir DIR       optional; writes prime_foreground_guard evidence
  --require-nonroot        fail if service.adb.root is 1
  -h, --help               show this help
USAGE
}

serial="HA2C5K1V"
artifact_dir=""
require_nonroot=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --artifact-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    --require-nonroot)
      require_nonroot=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "unknown_arg=$1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT
outdir=""
if [ -n "$artifact_dir" ]; then
  outdir="$artifact_dir/prime_foreground_guard"
  mkdir -p "$outdir"
fi

adb_scoped() {
  adb -s "$serial" "$@"
}

capture() {
  local name="$1"
  shift
  set +e
  "$@" > "$tmpdir/$name" 2>&1
  local rc="$?"
  set -e
  printf '%s=%s\n' "$name.rc" "$rc" >> "$tmpdir/capture_status.txt"
  return 0
}

capture adb_state adb_scoped get-state
capture boot_completed adb_scoped shell getprop sys.boot_completed
capture service_adb_root adb_scoped shell getprop service.adb.root
capture slot adb_scoped shell getprop ro.boot.slot_suffix
capture window adb_scoped shell dumpsys window
capture activity adb_scoped shell dumpsys activity activities
capture power adb_scoped shell dumpsys power
capture display adb_scoped shell dumpsys display

if [ -n "$outdir" ]; then
  cp -a "$tmpdir"/* "$outdir"/
fi

adb_state="$(tr -d '\r' < "$tmpdir/adb_state" | tail -n 1)"
boot_completed="$(tr -d '\r' < "$tmpdir/boot_completed" | tail -n 1)"
service_adb_root="$(tr -d '\r' < "$tmpdir/service_adb_root" | tail -n 1)"
slot="$(tr -d '\r' < "$tmpdir/slot" | tail -n 1)"

prime_player_re='com\.amazon\.avod\.thirdpartyclient/com\.amazon\.avod\.app\.PlayerActivity'
launcher_re='QuickstepLauncher'

player_focus=0
if grep -E "topResumedActivity=.*${prime_player_re}|mCurrentFocus=.*${prime_player_re}|mFocusedWindow=.*${prime_player_re}|ResumedActivity:.*${prime_player_re}" \
    "$tmpdir/window" "$tmpdir/activity" >/dev/null 2>&1; then
  player_focus=1
fi

launcher_focus=0
if grep -E "topResumedActivity=.*${launcher_re}|mCurrentFocus=.*${launcher_re}|mFocusedWindow=.*${launcher_re}|ResumedActivity:.*${launcher_re}" \
    "$tmpdir/window" "$tmpdir/activity" >/dev/null 2>&1; then
  launcher_focus=1
fi

display_off=0
if grep -E 'state OFF, committedState OFF|mScreenState=OFF|Display Power: state=OFF|mWakefulness=Asleep' \
    "$tmpdir/display" "$tmpdir/power" >/dev/null 2>&1; then
  display_off=1
fi

nonroot_ok=1
if [ "$require_nonroot" -eq 1 ] && [ "$service_adb_root" = "1" ]; then
  nonroot_ok=0
fi

clean=1
if [ "$adb_state" != "device" ]; then
  clean=0
fi
if [ "$boot_completed" != "1" ]; then
  clean=0
fi
if [ "$nonroot_ok" -ne 1 ]; then
  clean=0
fi
if [ "$player_focus" -ne 1 ]; then
  clean=0
fi
if [ "$launcher_focus" -ne 0 ]; then
  clean=0
fi
if [ "$display_off" -ne 0 ]; then
  clean=0
fi

printf 'serial=%s\n' "$serial"
printf 'artifact_dir=%s\n' "$artifact_dir"
printf 'slot=%s\n' "$slot"
printf 'adb_state=%s\n' "$adb_state"
printf 'boot_completed=%s\n' "$boot_completed"
printf 'service.adb.root=%s\n' "$service_adb_root"
printf 'require_nonroot=%s\n' "$require_nonroot"
printf 'nonroot_ok=%s\n' "$nonroot_ok"
printf 'prime_player_foreground_focus=%s\n' "$player_focus"
printf 'launcher_foreground_focus=%s\n' "$launcher_focus"
printf 'display_off_current_state=%s\n' "$display_off"

if [ "$clean" -eq 1 ]; then
  echo 'classification=prime_foreground_clean_for_finish'
  exit 0
fi

echo 'classification=prime_foreground_not_clean_for_finish'
exit 20
