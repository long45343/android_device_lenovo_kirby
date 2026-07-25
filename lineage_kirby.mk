#
# Copyright (C) 2024-2026 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#

# Inherit common LineageOS tablet config
$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit_only.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/full_base.mk)

# Inherit device tree
$(call inherit-product, device/lenovo/kirby/device.mk)

# Inherit LineageOS product config
$(call inherit-product, vendor/lineage/config/common_full_tablet_wifionly.mk)

PRODUCT_NAME := lineage_kirby
PRODUCT_DEVICE := kirby
PRODUCT_MANUFACTURER := Lenovo
PRODUCT_BRAND := Lenovo
PRODUCT_MODEL := TB321FU

PRODUCT_GMS_CLIENTID_BASE := android-lenovo

# M8.467: gen_build_prop derives ro.product.locale from ProductLocales[0].
# Keep ja_JP first rather than adding a duplicate ro.product.locale property.
PRODUCT_LOCALES := ja_JP $(filter-out ja_JP,$(PRODUCT_LOCALES))

PRODUCT_BUILD_PROP_OVERRIDES += \
    DeviceName=kirby \
    DeviceProduct=kirby \
    BuildDesc="TB321FU-user 14 UKQ1.240826.001 TB321FU_CN_OPEN_USER_Q00002.0_W_ZUI_17.5.10.106_ST_260113 release-keys" \
    BuildFingerprint=Lenovo/TB321FU_PRC/TB321FU:14/UKQ1.240826.001/TB321FU_CN_OPEN_USER_Q00002.0_W_ZUI_17.5.10.106_ST_260113:user/release-keys

# M8.255: keep the development build userdebug/debuggable, but avoid exposing
# test-keys through app-visible build tags when the fingerprint/description are
# already stock release-key values. This targets protected-media app policy
# checks without weakening ADB/failback access during bring-up.
PRODUCT_SYSTEM_PROPERTIES += \
    ro.build.tags=release-keys \
    ro.system.build.tags=release-keys

PRODUCT_PRODUCT_PROPERTIES += \
    ro.build.tags=release-keys \
    ro.product.build.tags=release-keys

PRODUCT_SYSTEM_EXT_PROPERTIES += \
    ro.build.tags=release-keys \
    ro.system_ext.build.tags=release-keys

PRODUCT_VENDOR_PROPERTIES += \
    ro.vendor.build.tags=release-keys

PRODUCT_ODM_PROPERTIES += \
    ro.odm.build.tags=release-keys

# Keep init_boot ramdisk as close to stock as possible.
PRODUCT_PACKAGES := $(filter-out toolbox_ramdisk,$(PRODUCT_PACKAGES))
