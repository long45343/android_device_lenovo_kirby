#
# Copyright (C) 2024-2026 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#

# Inherit common LineageOS tablet config
$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit_only.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/full_base.mk)

# Inherit device tree
$(call inherit-product, device/lenovo/TB321FU/device.mk)

# Inherit LineageOS product config
$(call inherit-product, vendor/lineage/config/common_full_tablet_wifionly.mk)

PRODUCT_NAME := lineage_TB321FU
PRODUCT_DEVICE := TB321FU
PRODUCT_MANUFACTURER := LENOVO
PRODUCT_BRAND := Lenovo
PRODUCT_MODEL := TB321FU

PRODUCT_GMS_CLIENTID_BASE := android-lenovo

PRODUCT_BUILD_PROP_OVERRIDES += \
    DeviceName=TB321FU \
    DeviceProduct=TB321FU \
    BuildDesc="TB321FU-user 14 UKQ1.240826.001 TB321FU_CN_OPEN_USER_Q00002.0_W_ZUI_17.5.10.106_ST_260113 release-keys" \
    BuildFingerprint=Lenovo/TB321FU_PRC/TB321FU:14/UKQ1.240826.001/TB321FU_CN_OPEN_USER_Q00002.0_W_ZUI_17.5.10.106_ST_260113:user/release-keys

# Keep init_boot ramdisk as close to stock as possible.
PRODUCT_PACKAGES := $(filter-out toolbox_ramdisk,$(PRODUCT_PACKAGES))
