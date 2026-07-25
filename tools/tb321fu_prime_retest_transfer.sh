#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: tb321fu_prime_retest_transfer.sh [options]

Options:
  --packet-dir DIR      Closure packet directory.
  --streaming FILE      Reviewed Prime streaming human_playback_result.env.
  --downloaded FILE     Reviewed Prime downloaded/new-download human_playback_result.env.
  --write               Actually copy into the packet. Default is dry-run.
  --overwrite           Allow replacing existing packet env files.
  -h, --help            Show this help.

Default mode is dry-run. This wrapper does not use adb, fastboot, reboot,
launch apps, build, flash, wipe data, modify metadata, or inspect userdata.
It only calls tb321fu_closure_packet_transfer.sh for Prime streaming/downloaded
env files after that tool's pass-ready checks.

After M8.944, --streaming and --downloaded are required. Do not rely on stale
M8.852/M8.890 retest packet defaults.
USAGE
}

packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8861_clean_20260713_184501"
streaming=""
downloaded=""
write=0
overwrite=0

while (($#)); do
  case "$1" in
    --packet-dir)
      packet_dir="${2:?missing value for --packet-dir}"
      shift 2
      ;;
    --streaming)
      streaming="${2:?missing value for --streaming}"
      shift 2
      ;;
    --downloaded)
      downloaded="${2:?missing value for --downloaded}"
      shift 2
      ;;
    --write)
      write=1
      shift
      ;;
    --overwrite)
      overwrite=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "${streaming}" || -z "${downloaded}" ]]; then
  echo "--streaming and --downloaded are required reviewed Prime env paths" >&2
  echo "Prime envs must include a supported runtime contract: legacy M8.935, strict M8.973, M8.985 secure-exit, M9.010 exact PowerOn guard, M9.042 secure-video-exempt PowerOn guard, M9.053 protected-RGB target suppression, or M9.088 present-fence-disabled protected-RGB suppression." >&2
  usage >&2
  exit 2
fi

cmd=(
  device/lenovo/kirby/tools/tb321fu_closure_packet_transfer.sh
  --packet-dir "${packet_dir}"
  --prime-streaming "${streaming}"
  --prime-downloaded "${downloaded}"
)

if (( overwrite )); then
  cmd+=(--overwrite)
fi

if (( ! write )); then
  cmd+=(--dry-run)
fi

printf 'packet_dir=%s\n' "${packet_dir}"
printf 'streaming=%s\n' "${streaming}"
printf 'downloaded=%s\n' "${downloaded}"
printf 'mode=%s\n' "$([[ "${write}" == "1" ]] && printf write || printf dry-run)"
printf 'device_operation=none\n'
printf 'command='
printf '%q ' "${cmd[@]}"
printf '\n\n'

exec "${cmd[@]}"
