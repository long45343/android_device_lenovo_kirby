#!/usr/bin/env bash
set -euo pipefail

SERIAL="${1:-HA2C5K1V}"
ARTIFACT_DIR="${2:-/tmp/m8148_capture}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SMOKE_SCRIPT="${SCRIPT_DIR}/tb321fu_camera_capture_smoke.py"

echo "[M8148] verify adb visibility: serial=${SERIAL}"
adb -s "${SERIAL}" devices -l

echo "[M8148] run capture smoke"
python3 "${SMOKE_SCRIPT}" --serial "${SERIAL}" --artifact-dir "${ARTIFACT_DIR}"

echo "[M8148] summary"
if [[ -f "${ARTIFACT_DIR}/summary.txt" ]]; then
  cat "${ARTIFACT_DIR}/summary.txt"
else
  echo "summary.txt not found at ${ARTIFACT_DIR}"
  exit 1
fi

if [[ -f "${ARTIFACT_DIR}/m8148_capture_decision.txt" ]]; then
  echo "[M8148] decision"
  cat "${ARTIFACT_DIR}/m8148_capture_decision.txt"
fi
