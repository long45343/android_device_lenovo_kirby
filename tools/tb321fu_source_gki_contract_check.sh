#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../../../.." && pwd)"

board_config="$repo_root/device/lenovo/kirby/BoardConfig.mk"
kernel_task="$repo_root/vendor/lineage/build/tasks/kernel.mk"
review_spec="$repo_root/device_info/review_specs/tb321fu_boot_chain_spec.json"
fragment="$repo_root/device/lenovo/kirby/kernel/source_gki_tb321fu.config"
kernel_source="$repo_root/kernel/google/android14-6.1-2024-11_r1"

failures=0

pass() {
  printf 'PASS %s\n' "$*"
}

fail() {
  printf 'FAIL %s\n' "$*" >&2
  failures=$((failures + 1))
}

check_file() {
  local path="$1"
  if [[ -f "$path" ]]; then
    pass "file exists: ${path#$repo_root/}"
  else
    fail "missing file: ${path#$repo_root/}"
  fi
}

check_dir() {
  local path="$1"
  if [[ -d "$path" ]]; then
    pass "directory exists: ${path#$repo_root/}"
  else
    fail "missing directory: ${path#$repo_root/}"
  fi
}

check_contains() {
  local path="$1"
  local pattern="$2"
  local label="${3:-$pattern}"
  if [[ ! -f "$path" ]]; then
    fail "cannot check missing file: ${path#$repo_root/}"
    return
  fi
  if grep -Fq -- "$pattern" "$path"; then
    pass "${path#$repo_root/} contains ${label}"
  else
    fail "${path#$repo_root/} missing ${label}"
  fi
}

check_omits() {
  local path="$1"
  local pattern="$2"
  local label="${3:-$pattern}"
  if [[ ! -f "$path" ]]; then
    fail "cannot check missing file: ${path#$repo_root/}"
    return
  fi
  if grep -Fq -- "$pattern" "$path"; then
    fail "${path#$repo_root/} unexpectedly contains ${label}"
  else
    pass "${path#$repo_root/} omits ${label}"
  fi
}

check_file "$board_config"
check_file "$kernel_task"
check_file "$review_spec"
check_file "$fragment"
check_dir "$kernel_source"

check_contains "$board_config" 'TARGET_KERNEL_SOURCE := kernel/google/android14-6.1-2024-11_r1'
check_contains "$board_config" 'TARGET_KERNEL_ARCH := arm64'
check_contains "$board_config" 'TARGET_KERNEL_CONFIG := gki_defconfig'
check_contains "$board_config" 'TARGET_KERNEL_CONFIG_EXT := $(DEVICE_PATH)/kernel/source_gki_tb321fu.config'
check_contains "$board_config" 'TARGET_KERNEL_VERSION := 6.1'
check_contains "$board_config" 'TARGET_KERNEL_IMAGE_ONLY := true'
check_contains "$board_config" 'TARGET_KERNEL_SKIP_DTBS := true'
check_contains "$board_config" 'TARGET_KERNEL_ADDITIONAL_FLAGS += HOSTCFLAGS= HOSTLDFLAGS= HOSTLDLIBS='
check_contains "$board_config" 'TARGET_PREBUILT_DTB := $(DEVICE_PATH)/prebuilt/dtbs/qcom-sm8650-lenovo-TB321FU.dtb'
check_contains "$board_config" 'BOARD_PREBUILT_DTBOIMAGE := $(DEVICE_PATH)/prebuilt/dtbo_full.img'
check_contains "$board_config" 'TARGET_NEEDS_DTBOIMAGE := false'
check_omits "$board_config" 'TARGET_FORCE_PREBUILT_KERNEL'
check_omits "$board_config" 'TARGET_PREBUILT_KERNEL :='

check_contains "$fragment" 'CONFIG_RFKILL=y'

check_contains "$kernel_task" 'ifeq ($(TARGET_KERNEL_IMAGE_ONLY),true)'
check_contains "$kernel_task" 'ifneq ($(TARGET_KERNEL_SKIP_DTBS),true)'
check_contains "$kernel_task" 'Skipping DTB build for Image-only kernel build'

check_contains "$review_spec" '"TARGET_KERNEL_SOURCE": "kernel/google/android14-6.1-2024-11_r1"'
check_contains "$review_spec" '"TARGET_KERNEL_CONFIG_EXT": "$(DEVICE_PATH)/kernel/source_gki_tb321fu.config"'
check_contains "$review_spec" '"TARGET_KERNEL_IMAGE_ONLY": "true"'
check_contains "$review_spec" '"TARGET_KERNEL_SKIP_DTBS": "true"'
check_contains "$review_spec" '"TARGET_KERNEL_ADDITIONAL_FLAGS": "HOSTCFLAGS= HOSTLDFLAGS= HOSTLDLIBS="'
check_contains "$review_spec" '"TARGET_PREBUILT_DTB": "$(DEVICE_PATH)/prebuilt/dtbs/qcom-sm8650-lenovo-TB321FU.dtb"'
check_contains "$review_spec" '"BOARD_PREBUILT_DTBOIMAGE": "$(DEVICE_PATH)/prebuilt/dtbo_full.img"'

if [[ -f "$kernel_source/Makefile" ]]; then
  check_contains "$kernel_source/Makefile" 'SUBLEVEL = 112' 'kernel sublevel 112'
fi

if (( failures == 0 )); then
  printf 'SUMMARY source_gki_contract=pass failures=0\n'
else
  printf 'SUMMARY source_gki_contract=fail failures=%d\n' "$failures" >&2
  exit 1
fi
