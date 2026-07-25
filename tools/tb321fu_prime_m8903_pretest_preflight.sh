#!/usr/bin/env bash
set -euo pipefail

cd /mnt/ssd2/lineage-23-TB321FU
exec device/lenovo/kirby/tools/tb321fu_prime_m8852_pretest_preflight.sh "$@"
