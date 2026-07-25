#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_m9042_flash_preflight_resume.sh [options]

Options:
  --serial SERIAL             Default: HA2C5K1V.
  --product-out DIR           Default: out/target/product/kirby.
  --artifact-dir DIR          Default: /mnt/ssd2/tb321fu_image_backups/m9042_prime_flash_preflight_resume_<timestamp>.
  --expected-vendor-sha SHA   Default: M9.042 vendor.img SHA-256.
  --boot-wait-seconds N       Default: 240.
  --dry-run                   Print the planned actions and write no files.
  --no-flash                  Run static checks and device visibility check only.
  -h, --help

Flash the M9.042 vendor_a candidate through the existing TB321FU
slot-A vendor-only lane, then wait for Android, force non-root ADB if needed,
and run the M9.042 read-only Prime runtime preflight.

This helper preserves the existing flash script's slot-B Recovery safe path and
does not touch userdata, metadata, slot-B images, boot, init_boot, vendor_boot,
dtbo, product, system, or system_ext.
USAGE
}

serial="HA2C5K1V"
product_out=""
artifact_dir=""
expected_vendor_sha="216eb26d91cc0c37d355057ed3ac16aa9320ff24b7dac65a6ebaecf1961ac80e"
boot_wait_seconds="240"
dry_run=0
no_flash=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --product-out)
      product_out="${2:?missing value for --product-out}"
      shift 2
      ;;
    --artifact-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    --expected-vendor-sha)
      expected_vendor_sha="${2:?missing value for --expected-vendor-sha}"
      shift 2
      ;;
    --boot-wait-seconds)
      boot_wait_seconds="${2:?missing value for --boot-wait-seconds}"
      shift 2
      ;;
    --dry-run)
      dry_run=1
      shift
      ;;
    --no-flash)
      no_flash=1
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

if ! [[ "${boot_wait_seconds}" =~ ^[1-9][0-9]*$ ]]; then
  echo "--boot-wait-seconds must be a positive integer" >&2
  exit 2
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
repo_root="$(cd "${script_dir}/../../../.." && pwd -P)"

if [[ -z "${product_out}" ]]; then
  product_out="${repo_root}/out/target/product/kirby"
fi
product_out="$(cd "${product_out}" && pwd -P)"

if [[ -z "${artifact_dir}" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/m9042_prime_flash_preflight_resume_$(date +%Y%m%d_%H%M%S)"
fi

vendor_img="${product_out}/vendor.img"
vendor_build_prop="${product_out}/vendor/build.prop"
flash_script="${script_dir}/flash_tb321fu_slot_a_vendor_only.sh"
preflight_script="${script_dir}/tb321fu_prime_m9042_readonly_preflight.sh"
watch_script="${script_dir}/tb321fu_prime_m8952_crash_watch_collect.sh"
boot_chain_checker="${repo_root}/tools/tb321fu/check_boot_chain.py"
source_gki_contract="${script_dir}/tb321fu_source_gki_contract_check.sh"

adb_bin="adb"
fastboot_bin="fastboot"

host_adb="${repo_root}/out/host/linux-x86/bin/adb"
host_fastboot="${repo_root}/out/host/linux-x86/bin/fastboot"
if [[ -x "${host_adb}" ]]; then
  adb_bin="${host_adb}"
fi
if [[ -x "${host_fastboot}" ]]; then
  fastboot_bin="${host_fastboot}"
fi

if (( dry_run )); then
  cat <<EOF
dry_run=1
serial=${serial}
product_out=${product_out}
artifact_dir=${artifact_dir}
expected_vendor_sha=${expected_vendor_sha}
planned_actions=verify_m9042_vendor_img,check_boot_chain,source_gki_contract,check_device_visibility,flash_vendor_a,wait_boot,adb_unroot_if_needed,m9042_readonly_preflight,write_watcher_command
flash_script=${flash_script}
preflight_script=${preflight_script}
watch_script=${watch_script}
EOF
  exit 0
fi

mkdir -p "${artifact_dir}"

summary="${artifact_dir}/summary.env"
static_log="${artifact_dir}/static_checks.log"
device_visibility_log="${artifact_dir}/device_visibility_before_flash.txt"
flash_log="${artifact_dir}/flash_vendor_a.log"
boot_wait_log="${artifact_dir}/boot_wait_samples.tsv"
postflash_preflight_dir="${artifact_dir}/postflash_m9042_preflight"
watch_command="${artifact_dir}/start_watcher_m9042_command.sh"

write_summary() {
  local classification="$1"
  local result="$2"
  {
    printf 'timestamp=%s\n' "$(date -Is)"
    printf 'classification=%s\n' "${classification}"
    printf 'result=%s\n' "${result}"
    printf 'artifact_dir=%s\n' "${artifact_dir}"
    printf 'serial=%s\n' "${serial}"
    printf 'product_out=%s\n' "${product_out}"
    printf 'vendor_img=%s\n' "${vendor_img}"
    printf 'expected_vendor_sha=%s\n' "${expected_vendor_sha}"
    if [[ -f "${vendor_img}" ]]; then
      printf 'vendor_img_sha256=%s\n' "$(sha256sum "${vendor_img}" | awk '{print $1}')"
    else
      printf 'vendor_img_sha256=missing\n'
    fi
    printf 'no_flash=%s\n' "${no_flash}"
    printf 'static_log=%s\n' "${static_log}"
    printf 'device_visibility_log=%s\n' "${device_visibility_log}"
    printf 'flash_log=%s\n' "${flash_log}"
    printf 'postflash_preflight_dir=%s\n' "${postflash_preflight_dir}"
    printf 'watch_command=%s\n' "${watch_command}"
  } > "${summary}"
}

fail() {
  local classification="$1"
  local message="$2"
  echo "${message}" >&2
  printf 'error=%s\n' "${message}" >> "${summary}" 2>/dev/null || true
  exit 1
}

require_file() {
  local path="$1"
  if [[ ! -f "${path}" ]]; then
    write_summary "prime_m9042_flash_preflight_resume_missing_file" "fail"
    fail "prime_m9042_flash_preflight_resume_missing_file" "missing required file: ${path}"
  fi
}

require_file "${vendor_img}"
require_file "${vendor_build_prop}"
require_file "${flash_script}"
require_file "${preflight_script}"
require_file "${watch_script}"
require_file "${boot_chain_checker}"
require_file "${source_gki_contract}"

actual_vendor_sha="$(sha256sum "${vendor_img}" | awk '{print $1}')"
if [[ "${actual_vendor_sha}" != "${expected_vendor_sha}" ]]; then
  write_summary "prime_m9042_flash_preflight_resume_vendor_sha_mismatch" "fail"
  fail "prime_m9042_flash_preflight_resume_vendor_sha_mismatch" \
    "vendor.img sha256 mismatch: expected ${expected_vendor_sha}, got ${actual_vendor_sha}"
fi

{
  printf '# %s\n' "$(date -Is)"
  printf 'vendor_img_sha256=%s\n' "${actual_vendor_sha}"
  rg -n 'tb321fu_secure_video_exempt_client_fallback|tb321fu_disable_protected_client_target|tb321fu_poweron_guard_commit_admission|tb321fu_poweron_guard_max_suppressed_frames' \
    "${vendor_build_prop}"
  python3 "${boot_chain_checker}" --checks all --product-out "${product_out}"
  "${source_gki_contract}"
} > "${static_log}" 2>&1

if ! grep -q 'debug.display.tb321fu_secure_video_exempt_client_fallback=1' "${vendor_build_prop}" ||
   ! grep -q 'debug.sf.tb321fu_disable_protected_client_target=0' "${vendor_build_prop}" ||
   ! grep -q 'debug.display.tb321fu_poweron_guard_commit_admission=1' "${vendor_build_prop}" ||
   ! grep -q 'debug.display.tb321fu_poweron_guard_max_suppressed_frames=18' "${vendor_build_prop}"; then
  write_summary "prime_m9042_flash_preflight_resume_prop_check_fail" "fail"
  fail "prime_m9042_flash_preflight_resume_prop_check_fail" \
    "built vendor/build.prop does not match M9.042 property boundary"
fi

if ! grep -q 'SUMMARY failures=0 warnings=0' "${static_log}" ||
   ! grep -q 'SUMMARY source_gki_contract=pass failures=0' "${static_log}"; then
  write_summary "prime_m9042_flash_preflight_resume_static_check_fail" "fail"
  fail "prime_m9042_flash_preflight_resume_static_check_fail" \
    "static boot-chain/source-GKI checks did not pass"
fi

{
  printf '# %s\n' "$(date -Is)"
  printf 'adb_devices:\n'
  "${adb_bin}" devices -l || true
  printf '\nadb_get_state:\n'
  "${adb_bin}" -s "${serial}" get-state || true
  printf '\nfastboot_devices:\n'
  "${fastboot_bin}" -s "${serial}" devices || true
  printf '\nlsusb:\n'
  lsusb || true
} > "${device_visibility_log}" 2>&1

adb_visible=0
fastboot_visible=0
if "${adb_bin}" devices | awk -v serial="${serial}" 'NR > 1 && $1 == serial { found=1 } END { exit(found ? 0 : 1) }'; then
  adb_visible=1
fi
if [[ -n "$("${fastboot_bin}" -s "${serial}" devices | awk -v serial="${serial}" '$1 == serial { print $1; exit }')" ]]; then
  fastboot_visible=1
fi

if (( no_flash )); then
  write_summary "prime_m9042_flash_preflight_resume_no_flash_static_ready" "pass"
  exit 0
fi

if (( adb_visible == 0 && fastboot_visible == 0 )); then
  write_summary "prime_m9042_flash_preflight_resume_device_not_visible" "fail"
  fail "prime_m9042_flash_preflight_resume_device_not_visible" \
    "device ${serial} is not visible in adb or fastboot"
fi

set +e
"${flash_script}" \
  --serial "${serial}" \
  --product-out "${product_out}" \
  --reboot \
  > "${flash_log}" 2>&1
flash_rc="$?"
set -e
if [[ "${flash_rc}" != "0" ]]; then
  write_summary "prime_m9042_flash_preflight_resume_flash_fail" "fail"
  printf 'flash_rc=%s\n' "${flash_rc}" >> "${summary}"
  exit "${flash_rc}"
fi

: > "${boot_wait_log}"
boot_completed=0
for second in $(seq 0 "${boot_wait_seconds}"); do
  state="$("${adb_bin}" -s "${serial}" get-state 2>/dev/null || true)"
  boot=""
  slot=""
  uid=""
  if [[ "${state}" == "device" ]]; then
    boot="$("${adb_bin}" -s "${serial}" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)"
    slot="$("${adb_bin}" -s "${serial}" shell getprop ro.boot.slot_suffix 2>/dev/null | tr -d '\r' || true)"
    uid="$("${adb_bin}" -s "${serial}" shell id -u 2>/dev/null | tr -d '\r' || true)"
  fi
  printf 'sample=%s\tstate=%s\tboot=%s\tslot=%s\tuid=%s\n' \
    "${second}" "${state:-none}" "${boot:-none}" "${slot:-none}" "${uid:-none}" \
    >> "${boot_wait_log}"
  if [[ "${boot}" == "1" ]]; then
    boot_completed=1
    break
  fi
  sleep 1
done

if (( boot_completed == 0 )); then
  write_summary "prime_m9042_flash_preflight_resume_boot_timeout" "fail"
  fail "prime_m9042_flash_preflight_resume_boot_timeout" \
    "timed out waiting for sys.boot_completed=1"
fi

uid="$("${adb_bin}" -s "${serial}" shell id -u 2>/dev/null | tr -d '\r' || true)"
if [[ "${uid}" != "2000" ]]; then
  "${adb_bin}" -s "${serial}" unroot > "${artifact_dir}/adb_unroot.log" 2>&1 || true
  "${adb_bin}" -s "${serial}" wait-for-device
  sleep 2
fi

set +e
"${preflight_script}" \
  --serial "${serial}" \
  --timeout-seconds 1 \
  --artifact-dir "${postflash_preflight_dir}" \
  > "${artifact_dir}/postflash_m9042_preflight_stdout.txt" \
  2> "${artifact_dir}/postflash_m9042_preflight_stderr.txt"
preflight_rc="$?"
set -e

cat > "${watch_command}" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
device/lenovo/kirby/tools/tb321fu_prime_m8952_crash_watch_collect.sh \\
  --serial "${serial}" \\
  --expected-runtime m9042 \\
  --timeout-seconds 1800 \\
  --interval-seconds 1 \\
  --exit-grace-seconds 3 \\
  --collect-on-timeout \\
  --artifact-dir "${artifact_dir}/watch_m9042"
EOF
chmod +x "${watch_command}"

if [[ "${preflight_rc}" != "0" ]]; then
  write_summary "prime_m9042_flash_preflight_resume_postflash_preflight_fail" "fail"
  printf 'flash_rc=%s\n' "${flash_rc}" >> "${summary}"
  printf 'postflash_preflight_rc=%s\n' "${preflight_rc}" >> "${summary}"
  exit "${preflight_rc}"
fi

write_summary "prime_m9042_flash_preflight_resume_postflash_preflight_pass" "pass"
printf 'flash_rc=%s\n' "${flash_rc}" >> "${summary}"
printf 'postflash_preflight_rc=%s\n' "${preflight_rc}" >> "${summary}"
find "${artifact_dir}" -type f ! -name sha256.txt -print0 | sort -z | xargs -0 sha256sum > "${artifact_dir}/sha256.txt"
