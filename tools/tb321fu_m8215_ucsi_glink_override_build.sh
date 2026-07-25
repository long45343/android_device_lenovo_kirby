#!/usr/bin/env bash
# Build and stage the TB321FU ucsi_glink.ko vendor_ramdisk override.
#
# This script intentionally does not flash anything. It converts the already
# source-owned M8.142 ucsi_glink GPIO359 guard into a runtime-effective module
# payload for the BoardConfig M8.205 override hook.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../../.." && pwd)"
KERNEL_SRC="${REPO_ROOT}/kernel/lenovo/TB321FU"
MODULE_REL="drivers/usb/typec/ucsi"
MODULE_NAME="ucsi_glink.ko"
OVERRIDE_DIR="${REPO_ROOT}/device/lenovo/kirby/prebuilt/overrides/vendor_ramdisk/lib/modules"
OVERRIDE_MODULE="${OVERRIDE_DIR}/${MODULE_NAME}"
STOCK_MODULE="${REPO_ROOT}/device/lenovo/kirby/prebuilt/vendor_ramdisk/lib/modules/${MODULE_NAME}"
KERNEL_OUT=""
JOBS="${JOBS:-$(nproc 2>/dev/null || echo 8)}"

usage() {
    cat <<USAGE
Usage: $(basename "$0") --kernel-out PATH [--jobs N]

Builds ${MODULE_NAME} from ${KERNEL_SRC}/${MODULE_REL} against an existing,
prepared TB321FU/Kirby kernel object directory and stages it at:

  ${OVERRIDE_MODULE}

Required preconditions:

  - PATH contains a prepared kernel object tree for the active TB321FU kernel.
  - PATH/.config exists and enables CONFIG_UCSI_QTI_GLINK=m.
  - PATH/Module.symvers exists, so the module is built against the same symbol
    versions as the target vendor_boot/vendor_ramdisk kernel module set.
  - The source contains the TB321FU guard parameter
    legacy_dpdm_gpio_switch_enabled, defaulting to false.

The script does not run vendor_boot packaging, flashing, adb, or fastboot.
USAGE
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --kernel-out)
            KERNEL_OUT="${2:-}"
            shift 2
            ;;
        --jobs|-j)
            JOBS="${2:-}"
            shift 2
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        *)
            echo "error: unknown argument: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

if [[ -z "${KERNEL_OUT}" ]]; then
    echo "error: --kernel-out is required" >&2
    usage >&2
    exit 2
fi

KERNEL_OUT="$(cd "${KERNEL_OUT}" && pwd)"

if [[ ! -d "${KERNEL_SRC}" ]]; then
    echo "error: missing kernel source: ${KERNEL_SRC}" >&2
    exit 1
fi

if [[ ! -f "${KERNEL_OUT}/.config" ]]; then
    echo "error: missing prepared kernel config: ${KERNEL_OUT}/.config" >&2
    exit 1
fi

if [[ ! -f "${KERNEL_OUT}/Module.symvers" ]]; then
    echo "error: missing Module.symvers in ${KERNEL_OUT}" >&2
    exit 1
fi

if ! grep -qx 'CONFIG_UCSI_QTI_GLINK=m' "${KERNEL_OUT}/.config"; then
    echo "error: ${KERNEL_OUT}/.config does not contain CONFIG_UCSI_QTI_GLINK=m" >&2
    exit 1
fi

if ! grep -q 'legacy_dpdm_gpio_switch_enabled' "${KERNEL_SRC}/${MODULE_REL}/ucsi_glink.c"; then
    echo "error: source guard parameter is missing from ucsi_glink.c" >&2
    exit 1
fi

CLANG_BIN="${REPO_ROOT}/prebuilts/clang/host/linux-x86/clang-r487747c/bin"
BUILD_TOOLS_BIN="${REPO_ROOT}/prebuilts/build-tools/linux-x86/bin"
if [[ -d "${CLANG_BIN}" ]]; then
    export PATH="${CLANG_BIN}:${PATH}"
fi
if [[ -d "${BUILD_TOOLS_BIN}" ]]; then
    export PATH="${BUILD_TOOLS_BIN}:${PATH}"
fi

make -C "${KERNEL_SRC}" \
    O="${KERNEL_OUT}" \
    ARCH=arm64 \
    LLVM=1 \
    LLVM_IAS=1 \
    -j"${JOBS}" \
    M="${MODULE_REL}" \
    modules

BUILT_MODULE="${KERNEL_OUT}/${MODULE_REL}/${MODULE_NAME}"
if [[ ! -f "${BUILT_MODULE}" ]]; then
    echo "error: expected built module not found: ${BUILT_MODULE}" >&2
    exit 1
fi

mkdir -p "${OVERRIDE_DIR}"
install -m 0644 "${BUILT_MODULE}" "${OVERRIDE_MODULE}"

if command -v modinfo >/dev/null 2>&1; then
    if ! modinfo "${OVERRIDE_MODULE}" | grep -q 'legacy_dpdm_gpio_switch_enabled'; then
        echo "error: staged module lacks legacy_dpdm_gpio_switch_enabled modinfo parameter" >&2
        exit 1
    fi
elif command -v strings >/dev/null 2>&1; then
    if ! strings "${OVERRIDE_MODULE}" | grep -q 'legacy_dpdm_gpio_switch_enabled'; then
        echo "error: staged module lacks legacy_dpdm_gpio_switch_enabled string" >&2
        exit 1
    fi
else
    echo "warning: neither modinfo nor strings is available; parameter check skipped" >&2
fi

if [[ -f "${STOCK_MODULE}" ]] && cmp -s "${STOCK_MODULE}" "${OVERRIDE_MODULE}"; then
    echo "error: staged override is byte-identical to stock prebuilt; source change is not effective" >&2
    exit 1
fi

cat <<DONE
staged ${OVERRIDE_MODULE}

Next packaging gate:
  build vendor_boot or the full image path that consumes device/lenovo/kirby/BoardConfig.mk

Runtime validation gate after flashing the generated vendor_boot/vendor stack:
  - confirm ucsi_glink exposes legacy_dpdm_gpio_switch_enabled with default N/false
  - confirm GPIO359 is no longer driven by ucsi_glink callback
  - confirm both physical speakers play as expected
  - confirm USB-C host/device/accessory paths still work
DONE
