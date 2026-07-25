#!/usr/bin/env bash
# Build and stage the TB321FU USB role-arbitration instrumentation modules.
#
# This script intentionally does not package images or flash anything. It
# converts the source-owned M8.348 UCSI/DWC3 instrumentation into
# vendor-ramdisk module overrides consumed by BoardConfig.mk.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../../.." && pwd)"
KERNEL_SRC="${REPO_ROOT}/kernel/lenovo/TB321FU"
OVERRIDE_DIR="${REPO_ROOT}/device/lenovo/kirby/prebuilt/overrides/vendor_ramdisk/lib/modules"
STOCK_DIR="${REPO_ROOT}/device/lenovo/kirby/prebuilt/vendor_ramdisk/lib/modules"
KERNEL_OUT=""
JOBS="${JOBS:-$(nproc 2>/dev/null || echo 8)}"

usage() {
    cat <<USAGE
Usage: $(basename "$0") --kernel-out PATH [--jobs N]

Builds and stages:

  drivers/usb/typec/ucsi/ucsi_glink.ko
  drivers/usb/dwc3/dwc3-msm.ko

Required preconditions:

  - PATH contains a prepared TB321FU/Kirby kernel object tree.
  - PATH/.config exists.
  - PATH/Module.symvers exists.
  - CONFIG_UCSI_QTI_GLINK=m.
  - CONFIG_USB_DWC3_MSM=m.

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

for config in CONFIG_UCSI_QTI_GLINK=m CONFIG_USB_DWC3_MSM=m; do
    if ! grep -qx "${config}" "${KERNEL_OUT}/.config"; then
        echo "error: ${KERNEL_OUT}/.config does not contain ${config}" >&2
        exit 1
    fi
done

for source in \
    "${KERNEL_SRC}/drivers/usb/typec/ucsi/ucsi.c" \
    "${KERNEL_SRC}/drivers/usb/typec/ucsi/ucsi_glink.c" \
    "${KERNEL_SRC}/drivers/usb/dwc3/dwc3-msm-core.c"; do
    if ! grep -q '\[TB321FU_USB_ROLE\]' "${source}"; then
        echo "error: missing TB321FU_USB_ROLE instrumentation in ${source}" >&2
        exit 1
    fi
done

CLANG_BIN="${REPO_ROOT}/prebuilts/clang/host/linux-x86/clang-r487747c/bin"
BUILD_TOOLS_BIN="${REPO_ROOT}/prebuilts/build-tools/linux-x86/bin"
if [[ -d "${CLANG_BIN}" ]]; then
    export PATH="${CLANG_BIN}:${PATH}"
fi
if [[ -d "${BUILD_TOOLS_BIN}" ]]; then
    export PATH="${BUILD_TOOLS_BIN}:${PATH}"
fi

build_module_dir() {
    local module_rel="$1"
    make -C "${KERNEL_SRC}" \
        O="${KERNEL_OUT}" \
        ARCH=arm64 \
        LLVM=1 \
        LLVM_IAS=1 \
        -j"${JOBS}" \
        M="${module_rel}" \
        modules
}

stage_module() {
    local module_rel="$1"
    local module_name="$2"
    local built_module="${KERNEL_OUT}/${module_rel}/${module_name}"
    local override_module="${OVERRIDE_DIR}/${module_name}"
    local stock_module="${STOCK_DIR}/${module_name}"

    if [[ ! -f "${built_module}" ]]; then
        echo "error: expected built module not found: ${built_module}" >&2
        exit 1
    fi

    mkdir -p "${OVERRIDE_DIR}"
    install -m 0644 "${built_module}" "${override_module}"

    if command -v strings >/dev/null 2>&1; then
        if ! strings "${override_module}" | grep -q '\[TB321FU_USB_ROLE\]'; then
            echo "error: staged module lacks TB321FU_USB_ROLE instrumentation: ${override_module}" >&2
            exit 1
        fi
    else
        echo "warning: strings is unavailable; instrumentation string check skipped for ${module_name}" >&2
    fi

    if [[ -f "${stock_module}" ]] && cmp -s "${stock_module}" "${override_module}"; then
        echo "error: staged override is byte-identical to stock prebuilt: ${module_name}" >&2
        exit 1
    fi

    sha256sum "${override_module}"
}

build_module_dir "drivers/usb/typec/ucsi"
build_module_dir "drivers/usb/dwc3"

stage_module "drivers/usb/typec/ucsi" "ucsi_glink.ko"
stage_module "drivers/usb/dwc3" "dwc3-msm.ko"

cat <<DONE
staged USB role-arbitration overrides in:
  ${OVERRIDE_DIR}

Next packaging gate:
  build vendor_boot or the full image path that consumes device/lenovo/kirby/BoardConfig.mk

Runtime validation gate after flashing:
  - confirm both modules contain TB321FU_USB_ROLE strings
  - run M8.346 usb1_dac_only
  - classify the artifact with M8.347 classifier
DONE
