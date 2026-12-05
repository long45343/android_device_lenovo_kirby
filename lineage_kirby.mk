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

# MindTheGapps：v9 基线包含 GApps（system_ext/product 内有 GmsCore、GSF、SpeechServices 等）。
# 上游改写后的设备树丢了这行继承，这里补回以与 v9 对齐。
$(call inherit-product, vendor/gapps/arm64/arm64-vendor.mk)

# Inherit LineageOS product config
$(call inherit-product, vendor/lineage/config/common_full_tablet_wifionly.mk)

# v9 基线为平板特性：决定 ro.build.characteristics 与 4 个 tablet RRO 的生成
PRODUCT_CHARACTERISTICS := tablet

PRODUCT_NAME := lineage_kirby
PRODUCT_DEVICE := kirby
# Match the Stock vendor/ODM identity and the Prime Video HD/L1 allowlist key.
# Brand remains title case; Stock reports the manufacturer in uppercase.
PRODUCT_MANUFACTURER := LENOVO
PRODUCT_BRAND := Lenovo
PRODUCT_MODEL := TB321FU

PRODUCT_GMS_CLIENTID_BASE := android-lenovo

# Trust the certificate embedded in the official MindTheGapps package in
# Recovery only. Production user builds intentionally do not offer the
# unsigned-package "Install anyway" bypass.
PRODUCT_EXTRA_RECOVERY_KEYS += \
    device/lenovo/kirby/security/mindthegapps

# M8.467: gen_build_prop derives ro.product.locale from ProductLocales[0].
# Keep ja_JP first rather than adding a duplicate ro.product.locale property.
PRODUCT_LOCALES := zh_CN ja_JP $(filter-out zh_CN ja_JP,$(PRODUCT_LOCALES))

# Keep app-visible build tags consistent with the stock release-key identity
# used above. The final unofficial profile remains userdebug, but Lineage's
# secure-ADB policy intentionally emits ro.debuggable=0 and ro.adb.secure=1;
# this block changes only identity-facing tags and does not reopen ADB.
PRODUCT_SYSTEM_PROPERTIES += \
    ro.build.tags=release-keys \
    ro.system.build.tags=release-keys \
    ro.config.zui.devicetype=PAD

PRODUCT_PRODUCT_PROPERTIES += \
    remote_provisioning.hostname=remoteprovisioning.googleapis.com \
    ro.build.tags=release-keys \
    ro.product.build.tags=release-keys

PRODUCT_SYSTEM_EXT_PROPERTIES += \
    ro.build.tags=release-keys \
    ro.system_ext.build.tags=release-keys

PRODUCT_VENDOR_PROPERTIES += \
    ro.vendor.build.tags=release-keys \
    vendor.gatekeeper.is_security_level_spu=0

PRODUCT_ODM_PROPERTIES += \
    ro.odm.build.tags=release-keys

# Keep init_boot ramdisk as close to stock as possible.
PRODUCT_PACKAGES := $(filter-out toolbox_ramdisk,$(PRODUCT_PACKAGES))

# The exact F v9 ZIP is selected with TARGET_BOOTANIMATION in BoardConfig.mk.
