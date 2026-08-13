#!/usr/bin/env bash
set -euo pipefail

mode=""
serial=""
output_file=""
stderr_file=""
pii_marker=""
max_seconds=""
adb_pid=""
filter_pid=""
watchdog_pid=""
fifo_path=""
artifact_root='/mnt/ssd2/tb321fu_image_backups/m9709_frp_authorization_v2_20260812_yM0k9T'

usage() {
  cat <<'EOF'
Usage:
  tb321fu_frp_gate_f_safe_logcat.sh --mode dump|stream \
    --serial HA2C5K1V --output FILE --stderr FILE --pii-marker FILE \
    [--max-seconds 1..180]

Collect only the fixed FRP/PDB/locksettings/audit tag set. Account-like lines
are discarded before the output file and produce only `pii_detected=yes` in
the marker. The collector invokes exactly one serial-scoped adb logcat command
and no other device command.

stream mode requires --max-seconds and terminates its one adb process when the
bound expires. dump mode rejects --max-seconds.
EOF
}

fail() {
  printf 'Gate F safe logcat: %s\n' "$*" >&2
  exit 2
}

cleanup() {
  if [[ -n "$watchdog_pid" && "$watchdog_pid" =~ ^[0-9]+$ ]] &&
     kill -0 "$watchdog_pid" 2>/dev/null; then
    kill "$watchdog_pid" 2>/dev/null || true
    wait "$watchdog_pid" 2>/dev/null || true
  fi
  if [[ -n "$adb_pid" && "$adb_pid" =~ ^[0-9]+$ ]] && kill -0 "$adb_pid" 2>/dev/null; then
    kill "$adb_pid" 2>/dev/null || true
    wait "$adb_pid" 2>/dev/null || true
  fi
  if [[ -n "$filter_pid" && "$filter_pid" =~ ^[0-9]+$ ]] &&
     kill -0 "$filter_pid" 2>/dev/null; then
    kill "$filter_pid" 2>/dev/null || true
    wait "$filter_pid" 2>/dev/null || true
  fi
  [[ -z "$fifo_path" ]] || rm -f -- "$fifo_path"
}
trap cleanup EXIT INT TERM

while (($#)); do
  case "$1" in
    --mode) mode="${2:?missing --mode value}"; shift 2 ;;
    --serial) serial="${2:?missing --serial value}"; shift 2 ;;
    --output) output_file="${2:?missing --output value}"; shift 2 ;;
    --stderr) stderr_file="${2:?missing --stderr value}"; shift 2 ;;
    --pii-marker) pii_marker="${2:?missing --pii-marker value}"; shift 2 ;;
    --max-seconds) max_seconds="${2:?missing --max-seconds value}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) fail "unknown option: $1" ;;
  esac
done

case "$mode" in dump|stream) ;; *) fail '--mode must be dump or stream' ;; esac
if [[ "$mode" == stream ]]; then
  [[ "$max_seconds" =~ ^[0-9]+$ ]] &&
    (( max_seconds >= 1 && max_seconds <= 180 )) ||
    fail 'stream mode requires --max-seconds from 1 through 180'
else
  [[ -z "$max_seconds" ]] || fail 'dump mode does not accept --max-seconds'
fi
[[ "$serial" == HA2C5K1V ]] || fail 'serial must be exactly HA2C5K1V'
common_parent=""
for path in "$output_file" "$stderr_file" "$pii_marker"; do
  [[ "$path" == /* ]] || fail 'all output paths must be absolute'
  [[ ! -L "$path" ]] || fail 'output paths must not be symlinks'
  parent="$(realpath "$(dirname "$path")" 2>/dev/null || true)"
  [[ -n "$parent" && -d "$parent" ]] || fail 'output parent is unavailable'
  [[ "$(realpath "$(dirname "$parent")")" == "$artifact_root" ]] ||
    fail 'output parent must be a direct child of the frozen M9.709 artifact root'
  if [[ -z "$common_parent" ]]; then
    common_parent="$parent"
  else
    [[ "$parent" == "$common_parent" ]] || fail 'all output paths must share one parent'
  fi
  [[ "$(realpath -m "$path")" == "$path" ]] || fail 'output path is not canonical'
done
[[ "$output_file" != "$stderr_file" && "$output_file" != "$pii_marker" &&
   "$stderr_file" != "$pii_marker" ]] || fail 'output paths must be distinct'
if [[ "$mode" == dump ]]; then
  [[ "$(basename "$output_file")" == frp_filtered_logcat.txt &&
     "$(basename "$stderr_file")" == frp_filtered_logcat.stderr &&
     "$(basename "$pii_marker")" == frp_filtered_logcat_pii.env ]] ||
    fail 'dump output basenames are not the fixed preflight set'
else
  [[ "$(basename "$output_file")" == pin_filtered_logcat.txt &&
     "$(basename "$stderr_file")" == pin_filtered_logcat.stderr &&
     "$(basename "$pii_marker")" == pin_filtered_logcat_pii.env ]] ||
    fail 'stream output basenames are not the fixed PIN-observer set'
fi
rm -f -- "$pii_marker"
: > "$output_file"
: > "$stderr_file"
fifo_path="$common_parent/.tb321fu_safe_logcat_fifo.$$"
[[ ! -e "$fifo_path" && ! -L "$fifo_path" ]] || fail 'private filter FIFO path already exists'
mkfifo -m 0600 "$fifo_path"

adb_bin="$(command -v adb || true)"
[[ -n "$adb_bin" && -x "$adb_bin" ]] || fail 'adb is unavailable'
declare -a adb_args=(
  -s "$serial" logcat -b all -v threadtime
  'PersistentDataBlockService:*'
  'FactoryResetProtectionManager:*'
  'LockSettingsService:*'
  'SyntheticPasswordManager:*'
  'auditd:*'
  '*:S'
)
[[ "$mode" == dump ]] && adb_args=(
  -s "$serial" logcat -b all -d -v threadtime
  'PersistentDataBlockService:*'
  'FactoryResetProtectionManager:*'
  'LockSettingsService:*'
  'SyntheticPasswordManager:*'
  'auditd:*'
  '*:S'
)

awk -v marker="$pii_marker" '
  /Account \{name=/ || /[[:alnum:]._%+-]+@[[:alnum:]-]+(\.[[:alnum:]-]+)*\.[[:alpha:]][[:alpha:]]+/ {
    if (!marked) {
      print "pii_detected=yes" > marker
      close(marker)
      marked = 1
    }
    next
  }
  { print; fflush() }
' < "$fifo_path" > "$output_file" &
filter_pid=$!

"$adb_bin" "${adb_args[@]}" > "$fifo_path" 2> "$stderr_file" &
adb_pid=$!
if [[ "$mode" == stream ]]; then
  (
    sleep "$max_seconds"
    kill -TERM "$adb_pid" 2>/dev/null || true
  ) &
  watchdog_pid=$!
fi
set +e
wait "$adb_pid"
adb_rc=$?
adb_pid=""
if [[ -n "$watchdog_pid" ]]; then
  kill "$watchdog_pid" 2>/dev/null || true
  wait "$watchdog_pid" 2>/dev/null || true
  watchdog_pid=""
fi
wait "$filter_pid"
filter_rc=$?
filter_pid=""
set -e
rm -f -- "$fifo_path"
fifo_path=""
[[ "$filter_rc" == 0 ]] || exit "$filter_rc"
exit "$adb_rc"
