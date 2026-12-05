#
# Copyright (C) 2024-2026 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#

DEVICE_PATH := device/lenovo/kirby

# A/B
AB_OTA_UPDATER := true

# Use the crDroid Soong bootanimation module with the exact F v9 ZIP.
TARGET_BOOTANIMATION := device/lenovo/kirby/prebuilt/bootanimation.zip

# PRODUCT_BUILD_PROP_OVERRIDES exposes the Stock SKU through the app-facing
# product-property resolution order. Accept both the canonical Lineage device
# codename and that runtime SKU when Recovery checks an A/B OTA package.
TARGET_OTA_ASSERT_DEVICE := kirby|TB321FU

AB_OTA_PARTITIONS += \
    boot \
    dtbo \
    init_boot \
    odm \
    product \
    recovery \
    system \
    system_dlkm \
    system_ext \
    vbmeta \
    vbmeta_system \
    vendor \
    vendor_dlkm \
    vendor_boot

# Architecture
TARGET_ARCH := arm64
TARGET_ARCH_VARIANT := armv8-2a-dotprod
TARGET_CPU_ABI := arm64-v8a
TARGET_CPU_VARIANT := generic
TARGET_CPU_VARIANT_RUNTIME := kryo300

# Audio
AUDIO_FEATURE_ENABLED_DLKM := true
AUDIO_FEATURE_ENABLED_EXTENDED_COMPRESS_FORMAT := true
AUDIO_FEATURE_ENABLED_GEF_SUPPORT := true
AUDIO_FEATURE_ENABLED_GKI := true
AUDIO_FEATURE_ENABLED_INSTANCE_ID := true
AUDIO_FEATURE_ENABLED_AGM_HIDL := true
AUDIO_FEATURE_ENABLED_PAL_HIDL := true
AUDIO_FEATURE_ENABLED_PROXY_DEVICE := true
AUDIO_FEATURE_ENABLED_SSR := true
AUDIO_FEATURE_ENABLED_SVA_MULTI_STAGE := true
# TB321FU uses the stock ZUX sound_trigger.primary.pineapple blob. Keeping the
# opensource STHAL namespace enabled makes the source module shadow the blob.
BOARD_SUPPORTS_OPENSOURCE_STHAL := false
BOARD_SUPPORTS_SOUND_TRIGGER := true
BOARD_USES_ALSA_AUDIO := true
TARGET_PROVIDES_AUDIO_HAL := true
TARGET_PROVIDES_LIBAGM := true
TARGET_PROVIDES_LIBAR_PAL := true

# Bootloader
BOARD_VENDOR := lenovo
TARGET_SOC := pineapple
TARGET_BOOTLOADER_BOARD_NAME := pineapple
TARGET_NO_BOOTLOADER := true

# Boot image
BOARD_BOOT_HEADER_VERSION := 4
BOARD_INIT_BOOT_HEADER_VERSION := 4
BOARD_MKBOOTIMG_ARGS += --header_version $(BOARD_BOOT_HEADER_VERSION)
BOARD_MKBOOTIMG_INIT_ARGS += --header_version $(BOARD_INIT_BOOT_HEADER_VERSION)
BOARD_RAMDISK_USE_LZ4 := true
TB321FU_VENDOR_RAMDISK_MODULES_PATH := $(DEVICE_PATH)/prebuilt/vendor_ramdisk/lib/modules
TB321FU_VENDOR_RAMDISK_MODULES := $(wildcard $(TB321FU_VENDOR_RAMDISK_MODULES_PATH)/*.ko)
TB321FU_VENDOR_RAMDISK_MODULES_OVERRIDE_PATH := $(DEVICE_PATH)/prebuilt/overrides/vendor_ramdisk/lib/modules
TB321FU_VENDOR_RAMDISK_OVERRIDE_MODULES := $(wildcard $(TB321FU_VENDOR_RAMDISK_MODULES_OVERRIDE_PATH)/*.ko)
TB321FU_VENDOR_RAMDISK_OVERRIDE_NAMES := $(notdir $(TB321FU_VENDOR_RAMDISK_OVERRIDE_MODULES))

# Device-owned override hook for reviewed vendor-ramdisk module lanes. Stock
# prebuilts remain packaged unless a source-built module with the same filename
# is deliberately staged in the override path.
ifneq ($(strip $(TB321FU_VENDOR_RAMDISK_OVERRIDE_MODULES)),)
TB321FU_VENDOR_RAMDISK_MODULES := $(filter-out $(addprefix $(TB321FU_VENDOR_RAMDISK_MODULES_PATH)/,$(TB321FU_VENDOR_RAMDISK_OVERRIDE_NAMES)),$(TB321FU_VENDOR_RAMDISK_MODULES)) $(TB321FU_VENDOR_RAMDISK_OVERRIDE_MODULES)
endif

BOARD_VENDOR_RAMDISK_KERNEL_MODULES := $(TB321FU_VENDOR_RAMDISK_MODULES)
BOARD_VENDOR_RAMDISK_KERNEL_MODULES_LOAD := $(strip $(shell cat $(TB321FU_VENDOR_RAMDISK_MODULES_PATH)/modules.load))
BOARD_VENDOR_RAMDISK_KERNEL_MODULES_BLOCKLIST_FILE := $(TB321FU_VENDOR_RAMDISK_MODULES_PATH)/modules.blocklist

# DTB / DTBO
BOARD_INCLUDE_DTB_IN_BOOTIMG := true
TARGET_NEEDS_DTBOIMAGE := false
BOARD_PREBUILT_DTBIMAGE_DIR := $(DEVICE_PATH)/prebuilt/dtbs

# Kernel
# TB321FU uses GKI 6.1 (android14-6.1), prebuilt kernel from vendor
BOARD_USES_GENERIC_KERNEL_IMAGE := true
BOARD_KERNEL_BASE := 0x00000000
BOARD_KERNEL_PAGESIZE := 4096
BOARD_KERNEL_IMAGE_NAME := Image
BOARD_FLASH_BLOCK_SIZE := 262144  # BOARD_KERNEL_PAGESIZE * 64

# Kernel cmdline / bootconfig
# Keep these stock-compatible. ZUI 16.1.11 kernel/recovery hangs before USB
# transport when debug panic/first-stage console boot parameters are added.
BOARD_KERNEL_CMDLINE := video=vfb:640x400,bpp=32,memsize=3072000 nosoftlockup
BOARD_BOOTCONFIG := \
    androidboot.hardware=qcom \
    androidboot.memcg=1 \
    androidboot.usbcontroller=a600000.dwc3 \
    androidboot.load_modules_parallel=true \
    androidboot.hypervisor.protected_vm.supported=true \
    androidboot.product.vendor.sku=pineapple \
    androidboot.console=0

# Kernel — source-built official GKI core Image.
# Keep DTB/DTBO and module partitions on the current stock-derived binaries for
# the first reproduction-only source migration lane.
TARGET_KERNEL_SOURCE := kernel/google/android14-6.1-2024-11_r1
TARGET_KERNEL_ARCH := arm64
TARGET_KERNEL_CONFIG := gki_defconfig
TARGET_KERNEL_CONFIG_EXT := $(DEVICE_PATH)/kernel/source_gki_tb321fu.config
TARGET_KERNEL_VERSION := 6.1
TARGET_KERNEL_IMAGE_ONLY := true
TARGET_KERNEL_SKIP_DTBS := true
# Keep host BPF tooling on the host libc. The Lineage kernel task injects an
# old host sysroot by default, which can mis-link resolve_btfids after a config
# rebuild on this BP4A tree.
TARGET_KERNEL_ADDITIONAL_FLAGS += HOSTCFLAGS= HOSTLDFLAGS= HOSTLDLIBS=
TARGET_PREBUILT_KERNEL_HEADERS := kernel/prebuilts/msm_uapi_headers.tar.gz
TARGET_PREBUILT_DTB := $(DEVICE_PATH)/prebuilt/dtbs/qcom-sm8650-lenovo-TB321FU.dtb
BOARD_PREBUILT_DTBOIMAGE := $(DEVICE_PATH)/prebuilt/dtbo_full.img
BOARD_MKBOOTIMG_ARGS += --dtb $(TARGET_PREBUILT_DTB)
BOARD_KERNEL_SEPARATED_DTBO := false

# Recovery — TB321FU has a dedicated recovery partition (unusual for A/B)
BOARD_EXCLUDE_KERNEL_FROM_RECOVERY_IMAGE := true
BOARD_RECOVERY_IMAGE_PREPARE += mkdir -p $(TARGET_RECOVERY_ROOT_OUT)/vendor/firmware_mnt
TARGET_RECOVERY_FSTAB_GENRULE := tb321fu_recovery_fstab
TARGET_RECOVERY_PIXEL_FORMAT := RGBX_8888
TARGET_RECOVERY_USES_QTI_DRM := true
# Recovery's QTI minui selector is a Soong config, so publish it directly from
# the device tree instead of carrying a build/make export patch.
$(call soong_config_set_bool,recovery,target_recovery_uses_qti_drm,$(TARGET_RECOVERY_USES_QTI_DRM))
# Production fastbootd keeps fetch locked and read-only, but this unlocked
# bring-up target needs exact post-addon logical images for host AVB/FEC
# finalization without granting root Recovery ADB.
$(call soong_config_set_bool,fastbootd,allow_logical_fetch,true)
TARGET_RECOVERY_UI_LIB := librecovery_ui_tb321fu
TARGET_USERIMAGES_USE_EXT4 := true
TARGET_USERIMAGES_USE_F2FS := true

# Filesystem
TARGET_FS_CONFIG_GEN := $(DEVICE_PATH)/configs/config.fs

# Health
# The PMIC GLINK battery driver exposes a conventional charging toggle.  It
# does not provide battery bypass or hardware percentage-threshold control, so
# let Lineage's framework implement the percentage limit by monitoring battery
# level and toggling this exact node with a recharge margin.
$(call soong_config_set,lineage_health,charging_control_charging_path,/sys/class/power_supply/battery/charging_enable)
$(call soong_config_set_bool,lineage_health,charging_control_supports_toggle,true)
$(call soong_config_set_bool,lineage_health,charging_control_supports_bypass,false)
$(call soong_config_set_bool,lineage_health,charging_control_supports_deadline,false)
$(call soong_config_set_bool,lineage_health,charging_control_supports_limit,false)

# Metadata
BOARD_USES_METADATA_PARTITION := true

# Partitions
BOARD_BOOTIMAGE_PARTITION_SIZE := 100663296          # 96 MB  (0x6000000)
BOARD_VENDOR_BOOTIMAGE_PARTITION_SIZE := 100663296   # 96 MB  (0x6000000)
BOARD_INIT_BOOT_IMAGE_PARTITION_SIZE := 8388608      #  8 MB  (0x800000)
BOARD_DTBOIMG_PARTITION_SIZE := 25165824             # 24 MB  (0x1800000)
BOARD_RECOVERYIMAGE_PARTITION_SIZE := 104857600      # 100 MB (0x6400000)
BOARD_SUPER_PARTITION_SIZE := 13958643712            # 13.25 GB (0x340000000)

# Dynamic partitions — group qti_dynamic_partitions
BOARD_SUPER_PARTITION_GROUPS := qti_dynamic_partitions
BOARD_QTI_DYNAMIC_PARTITIONS_PARTITION_LIST := odm product system system_dlkm system_ext vendor vendor_dlkm
BOARD_QTI_DYNAMIC_PARTITIONS_SIZE := 13954449408    # SUPER_SIZE - 4 MiB overhead

# Slot-A runtime headroom required by MindTheGapps 16.0 sideload.
BOARD_SYSTEMIMAGE_PARTITION_SIZE := 1258291200      # 1200 MiB (0x4B000000)
BOARD_PRODUCTIMAGE_PARTITION_SIZE := 1610612736     # 1536 MiB (0x60000000)
BOARD_SYSTEM_EXTIMAGE_PARTITION_SIZE := 1342177280   # 1280 MiB (0x50000000)，取自 v9 payload.bin 实测值

# Preserve the exact ZUI 16.1.11.187 / Linux 6.1.68 DLKM pair in every
# target-files package. Omitting these images makes releasetools remove both
# logical partitions from super metadata during an A/B OTA, while the strict
# Phase3 AVB graph and first-stage fstab still require them.
BOARD_PREBUILT_SYSTEM_DLKMIMAGE := $(DEVICE_PATH)/prebuilt/system_dlkm_ZUI_16.1.11.187.img
BOARD_PREBUILT_VENDOR_DLKMIMAGE := $(DEVICE_PATH)/prebuilt/vendor_dlkm_ZUI_16.1.11.187.img

# Filesystem types (match stock: vendor/odm use erofs, system uses ext4)
BOARD_ODMIMAGE_FILE_SYSTEM_TYPE := erofs
BOARD_PRODUCTIMAGE_FILE_SYSTEM_TYPE := ext4
BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE := ext4
BOARD_SYSTEM_EXTIMAGE_FILE_SYSTEM_TYPE := ext4
BOARD_SYSTEM_DLKMIMAGE_FILE_SYSTEM_TYPE := ext4
BOARD_VENDORIMAGE_FILE_SYSTEM_TYPE := erofs
BOARD_VENDOR_DLKMIMAGE_FILE_SYSTEM_TYPE := erofs
BOARD_USERDATAIMAGE_FILE_SYSTEM_TYPE := f2fs

TARGET_COPY_OUT_ODM := odm
TARGET_COPY_OUT_PRODUCT := product
TARGET_COPY_OUT_SYSTEM_DLKM := system_dlkm
TARGET_COPY_OUT_SYSTEM_EXT := system_ext
TARGET_COPY_OUT_VENDOR := vendor
TARGET_COPY_OUT_VENDOR_DLKM := vendor_dlkm

# Display
TARGET_SCREEN_DENSITY := 400
TARGET_USES_VULKAN := true

# Platform
BOARD_USES_QCOM_HARDWARE := true
TARGET_BOARD_PLATFORM := pineapple
TARGET_BOARD_PLATFORM_GPU := qcom-adreno750
QCOM_BOARD_PLATFORMS += pineapple

# Properties
TARGET_ODM_PROP += $(DEVICE_PATH)/odm.prop
TARGET_PRODUCT_PROP += $(DEVICE_PATH)/product.prop
TARGET_SYSTEM_EXT_PROP += $(DEVICE_PATH)/system_ext.prop
TARGET_VENDOR_PROP += $(DEVICE_PATH)/vendor.prop

# SEPolicy
include device/qcom/sepolicy_vndr/SEPolicy.mk
SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS += $(DEVICE_PATH)/sepolicy/system_ext/private
BOARD_VENDOR_SEPOLICY_DIRS += $(DEVICE_PATH)/sepolicy/vendor

# VINTF
DEVICE_MANIFEST_FILE := device/lenovo/kirby/configs/vintf/manifest.xml
DEVICE_FRAMEWORK_COMPATIBILITY_MATRIX_FILE += \
    hardware/qcom-caf/common/vendor_framework_compatibility_matrix.xml \
    device/lenovo/kirby/configs/vintf/compatibility_matrix.xml

# Security patches
BOOT_SECURITY_PATCH := 2026-11-05
INIT_BOOT_SECURITY_PATCH := 2026-11-05
VENDOR_SECURITY_PATCH := 2026-11-05

# Verified Boot
BOARD_AVB_ENABLE := true
BOARD_AVB_MAKE_VBMETA_IMAGE_ARGS += --flags 0
BOARD_MOVE_GSI_AVB_KEYS_TO_VENDOR_BOOT := true

# Release owners may define the TB321FU_AVB_* variables below in this
# untracked/private include. Public AOSP keys remain the development fallback;
# their use is rejected by the production release gate.
TB321FU_AVB_PRIVATE_CONFIG := vendor/lineage-priv/keys/kirby-avb.mk
-include $(TB321FU_AVB_PRIVATE_CONFIG)

TB321FU_AVB_SIGNING_PROFILE ?= development
TB321FU_AVB_TOP_LEVEL_KEY_PATH ?= external/avb/test/data/testkey_rsa4096.pem
TB321FU_AVB_TOP_LEVEL_ALGORITHM ?= SHA256_RSA4096
TB321FU_AVB_BOOT_KEY_PATH ?= external/avb/test/data/testkey_rsa4096.pem
TB321FU_AVB_BOOT_ALGORITHM ?= SHA256_RSA4096
TB321FU_AVB_RECOVERY_KEY_PATH ?= external/avb/test/data/testkey_rsa4096.pem
TB321FU_AVB_RECOVERY_ALGORITHM ?= SHA256_RSA4096
TB321FU_AVB_SYSTEM_KEY_PATH ?= external/avb/test/data/testkey_rsa4096.pem
TB321FU_AVB_SYSTEM_ALGORITHM ?= SHA256_RSA4096

ifneq ($(TB321FU_AVB_SIGNING_PROFILE),development)
ifneq ($(TB321FU_AVB_SIGNING_PROFILE),production)
$(error Unsupported TB321FU_AVB_SIGNING_PROFILE "$(TB321FU_AVB_SIGNING_PROFILE)"; expected development or production)
endif
endif

ifeq ($(TB321FU_AVB_SIGNING_PROFILE),production)
ifneq ($(TB321FU_AVB_PRIVATE_CONFIG_LOADED),true)
$(error TB321FU production AVB signing requires $(TB321FU_AVB_PRIVATE_CONFIG) with TB321FU_AVB_PRIVATE_CONFIG_LOADED := true)
endif
ifeq ($(wildcard $(TB321FU_AVB_PRIVATE_CONFIG)),)
$(error TB321FU production AVB signing configuration is missing: $(TB321FU_AVB_PRIVATE_CONFIG))
endif

TB321FU_AVB_PRODUCTION_KEY_PATHS := \
    $(TB321FU_AVB_TOP_LEVEL_KEY_PATH) \
    $(TB321FU_AVB_BOOT_KEY_PATH) \
    $(TB321FU_AVB_RECOVERY_KEY_PATH) \
    $(TB321FU_AVB_SYSTEM_KEY_PATH)
ifneq ($(words $(TB321FU_AVB_PRODUCTION_KEY_PATHS)),4)
$(error TB321FU production AVB signing requires four nonempty key paths)
endif

TB321FU_AVB_PUBLIC_TEST_KEY_PATHS := \
    external/avb/test/data/testkey_rsa2048.pem \
    external/avb/test/data/testkey_rsa4096.pem
ifneq ($(filter $(TB321FU_AVB_PUBLIC_TEST_KEY_PATHS),$(TB321FU_AVB_PRODUCTION_KEY_PATHS)),)
$(error TB321FU production AVB signing rejects public AOSP test-key paths)
endif

TB321FU_AVB_MISSING_PRODUCTION_KEYS := $(foreach key,$(TB321FU_AVB_PRODUCTION_KEY_PATHS),$(if $(wildcard $(key)),,$(key)))
ifneq ($(strip $(TB321FU_AVB_MISSING_PRODUCTION_KEYS)),)
$(error TB321FU production AVB key file(s) missing: $(TB321FU_AVB_MISSING_PRODUCTION_KEYS))
endif

TB321FU_AVB_PRODUCTION_ALGORITHMS := \
    $(TB321FU_AVB_TOP_LEVEL_ALGORITHM) \
    $(TB321FU_AVB_BOOT_ALGORITHM) \
    $(TB321FU_AVB_RECOVERY_ALGORITHM) \
    $(TB321FU_AVB_SYSTEM_ALGORITHM)
ifneq ($(words $(TB321FU_AVB_PRODUCTION_ALGORITHMS)),4)
$(error TB321FU production AVB signing requires four nonempty algorithms)
endif
ifneq ($(strip $(filter-out SHA256_RSA2048 SHA256_RSA4096,$(TB321FU_AVB_PRODUCTION_ALGORITHMS))),)
$(error TB321FU production AVB signing allows only SHA256_RSA2048 or SHA256_RSA4096)
endif
endif

BOARD_AVB_KEY_PATH := $(TB321FU_AVB_TOP_LEVEL_KEY_PATH)
BOARD_AVB_ALGORITHM := $(TB321FU_AVB_TOP_LEVEL_ALGORITHM)
#
# Stock TB321FU boot / recovery / vbmeta_system images carry rollback index
# 1762300800. Keep our device-local AVB rollback floor pinned there until the
# branch timestamp reaches or exceeds stock, otherwise the bootloader can reject
# images before first-stage init executes.
TB321FU_AVB_STOCK_ROLLBACK_FLOOR := 1770249600

BOARD_AVB_BOOT_KEY_PATH := $(TB321FU_AVB_BOOT_KEY_PATH)
BOARD_AVB_BOOT_ALGORITHM := $(TB321FU_AVB_BOOT_ALGORITHM)
BOARD_AVB_BOOT_ROLLBACK_INDEX := $(TB321FU_AVB_STOCK_ROLLBACK_FLOOR)
BOARD_AVB_BOOT_ROLLBACK_INDEX_LOCATION := 3

BOARD_AVB_RECOVERY_KEY_PATH := $(TB321FU_AVB_RECOVERY_KEY_PATH)
BOARD_AVB_RECOVERY_ALGORITHM := $(TB321FU_AVB_RECOVERY_ALGORITHM)
BOARD_AVB_RECOVERY_ROLLBACK_INDEX := 1
BOARD_AVB_RECOVERY_ROLLBACK_INDEX_LOCATION := 1

# vbmeta_system chains: system, system_ext, product
BOARD_AVB_VBMETA_SYSTEM := system system_ext product
BOARD_AVB_VBMETA_SYSTEM_KEY_PATH := $(TB321FU_AVB_SYSTEM_KEY_PATH)
BOARD_AVB_VBMETA_SYSTEM_ALGORITHM := $(TB321FU_AVB_SYSTEM_ALGORITHM)
BOARD_AVB_VBMETA_SYSTEM_ROLLBACK_INDEX := $(TB321FU_AVB_STOCK_ROLLBACK_FLOOR)
BOARD_AVB_VBMETA_SYSTEM_ROLLBACK_INDEX_LOCATION := 2

# WiFi
BOARD_WLAN_DEVICE := qcwcn
BOARD_HOSTAPD_DRIVER := NL80211
BOARD_HOSTAPD_PRIVATE_LIB := lib_driver_cmd_$(BOARD_WLAN_DEVICE)
BOARD_WPA_SUPPLICANT_DRIVER := $(BOARD_HOSTAPD_DRIVER)
BOARD_WPA_SUPPLICANT_PRIVATE_LIB := $(BOARD_HOSTAPD_PRIVATE_LIB)
BOARD_WPA_SUPPLICANT_PRIVATE_LIB_EVENT := "ON"
WIFI_DRIVER_STATE_CTRL_PARAM := "/dev/wlan"
WIFI_DRIVER_STATE_OFF := "OFF"
WIFI_DRIVER_STATE_ON := "ON"
WIFI_FEATURE_HOSTAPD_11AX := true
WIFI_HIDL_FEATURE_AWARE := true
WIFI_HIDL_FEATURE_DUAL_INTERFACE := true
WIFI_HIDL_UNIFIED_SUPPLICANT_SERVICE_RC_ENTRY := true
WPA_SUPPLICANT_VERSION := VER_0_8_X

# Keep genfs compatibility aligned with the frozen vendor/board API level.
# Advertising 202604 imports the platform /class/typec label and conflicts
# with the stock-QTI vendor policy that owns that path on this API-34 device.
BOARD_GENFS_LABELS_VERSION := 202504

# Stock vendor is Android 14/SDK 34 even when paired with ZUX Android 16 system.
BOARD_SHIPPING_API_LEVEL := 34

# Inherit vendor blobs BoardConfig (populated in PHASE 2)
-include vendor/lenovo/kirby/BoardConfigVendor.mk
