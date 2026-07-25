#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: tb321fu_prime_visual_gate.sh [options]

Options:
  --serial SERIAL              default: HA2C5K1V
  --artifact-dir DIR           default: /mnt/ssd2/tb321fu_image_backups/...
  --watch-seconds N            optional read-only delay before a second snapshot

Run the read-only Prime visual-state collection and host-side interpretation as
one gate. This wrapper does not launch or stop apps, toggle root, set
properties, reboot, build, flash, or modify device data. Use it while the Prime
screen is still in the user-reported state.
EOF
}

serial="HA2C5K1V"
artifact_dir="/mnt/ssd2/tb321fu_image_backups/prime_visual_gate_$(date +%Y%m%d_%H%M%S)"
watch_seconds=""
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

mkdir -p "${artifact_dir}"

collect_args=(
  "${script_dir}/tb321fu_collect_prime_visual_state.sh"
  --serial "${serial}"
  --artifact-dir "${artifact_dir}"
)

if [ -n "${watch_seconds}" ]; then
  collect_args+=(--watch-seconds "${watch_seconds}")
fi

set +e
"${collect_args[@]}" > "${artifact_dir}/visual_collect_stdout.txt" \
  2> "${artifact_dir}/visual_collect_stderr.txt"
collect_rc="$?"
set -e

set +e
"${script_dir}/tb321fu_interpret_prime_visual_state.sh" \
  --artifact-dir "${artifact_dir}" \
  > "${artifact_dir}/visual_interpret_stdout.txt" \
  2> "${artifact_dir}/visual_interpret_stderr.txt"
interpret_rc="$?"
set -e

{
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'serial=%s\n' "${serial}"
  printf 'watch_seconds=%s\n' "${watch_seconds:-0}"
  printf 'collect_rc=%s\n' "${collect_rc}"
  printf 'interpret_rc=%s\n' "${interpret_rc}"
  printf '\n## interpretation\n'
  cat "${artifact_dir}/prime_visual_interpretation.txt" 2>/dev/null || true
  printf '\n## collector summary\n'
  cat "${artifact_dir}/summary.txt" 2>/dev/null || true
  printf '\n## collector stderr tail\n'
  tail -n 80 "${artifact_dir}/visual_collect_stderr.txt" 2>/dev/null || true
  printf '\n## interpreter stderr tail\n'
  tail -n 80 "${artifact_dir}/visual_interpret_stderr.txt" 2>/dev/null || true
} > "${artifact_dir}/prime_visual_gate_summary.txt"

cat "${artifact_dir}/prime_visual_gate_summary.txt"

if [ "${collect_rc}" -ne 0 ]; then
  exit "${collect_rc}"
fi
exit "${interpret_rc}"
