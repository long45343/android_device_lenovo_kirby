#
# Copyright (C) 2024-2026 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#


# Add common definitions for Qualcomm
$(call inherit-product, hardware/qcom-caf/common/common.mk)

# Keep standard updatable-APEX activation wiring.
$(call inherit-product, $(SRC_TARGET_DIR)/product/updatable_apex.mk)

# Keep preinstalled APEXes directly auditable as .apex containers. The release
# signing gate deliberately rejects .capex until it can attest both the
# compressed container and decompressed payload without ambiguity.
PRODUCT_COMPRESSED_APEX := false

# A/B — keep Virtual A/B baseline features, but do not inject generic
# fsck/linker payloads into vendor_boot; stock keeps those out of vendor ramdisk.
$(call inherit-product, $(SRC_TARGET_DIR)/product/virtual_ab_ota/vabc_features.mk)
# Keep init_boot close to stock: retain only the essential generic ramdisk
# pieces needed for first-stage init / Virtual A/B, and omit toolbox/debug
# payload that stock init_boot does not carry.
PRODUCT_PACKAGES += \
    init_first_stage \
    snapuserd_ramdisk \
    ramdisk-build.prop

AB_OTA_POSTINSTALL_CONFIG += \
    RUN_POSTINSTALL_system=true \
    POSTINSTALL_PATH_system=system/bin/backuptool_postinstall.sh \
    FILESYSTEM_TYPE_system=ext4 \
    POSTINSTALL_OPTIONAL_system=true

AB_OTA_POSTINSTALL_CONFIG += \
    RUN_POSTINSTALL_vendor=true \
    POSTINSTALL_PATH_vendor=bin/checkpoint_gc \
    FILESYSTEM_TYPE_vendor=erofs \
    POSTINSTALL_OPTIONAL_vendor=true

PRODUCT_PACKAGES += \
    checkpoint_gc \
    otapreopt_script \
    update_engine \
    update_engine_sideload \
    update_verifier

# A/B slot health.  Normal Android needs the QTI boot HAL and update_verifier
# so the current slot is marked successful after a verified boot.  Keep bootctl
# in the system image as the local validation tool for this path.
PRODUCT_PACKAGES += \
    bootctl

# Audio
PRODUCT_PACKAGES += \
    android.hardware.audio@7.1-impl \
    android.hardware.audio.effect@7.0-impl \
    android.hardware.bluetooth.audio-impl \
    android.hardware.soundtrigger@2.3-impl \
    audio.bluetooth.default \
    audio.r_submix.default \
    audio.usb.default \
    libagm_compress_plugin \
    libagm_mixer_plugin \
    libagm_pcm_plugin \
    libbatterylistener \
    libhfp_pal \
    libqcompostprocbundle \
    libqcomvisualizer \
    libqcomvoiceprocessing \
    libvolumelistener \
    sound_trigger.primary.pineapple

PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.audio.low_latency.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.audio.low_latency.xml \
    frameworks/native/data/etc/android.hardware.bluetooth.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.bluetooth.xml \
    frameworks/native/data/etc/android.hardware.bluetooth_le.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.bluetooth_le.xml \
frameworks/av/services/audiopolicy/config/default_volume_tables.xml:$(TARGET_COPY_OUT_VENDOR)/etc/default_volume_tables.xml \
frameworks/av/services/audiopolicy/config/a2dp_audio_policy_configuration.xml:$(TARGET_COPY_OUT_VENDOR)/etc/a2dp_audio_policy_configuration.xml \
frameworks/av/services/audiopolicy/config/r_submix_audio_policy_configuration.xml:$(TARGET_COPY_OUT_VENDOR)/etc/r_submix_audio_policy_configuration.xml \
frameworks/av/services/audiopolicy/config/usb_audio_policy_configuration.xml:$(TARGET_COPY_OUT_VENDOR)/etc/usb_audio_policy_configuration.xml \
hardware/qcom-caf/sm8650/audio/primary-hal/configs/common/bluetooth_qti_audio_policy_configuration.xml:$(TARGET_COPY_OUT_VENDOR)/etc/bluetooth_qti_audio_policy_configuration.xml \
hardware/qcom-caf/sm8650/audio/primary-hal/configs/common/bluetooth_qti_hearing_aid_audio_policy_configuration.xml:$(TARGET_COPY_OUT_VENDOR)/etc/bluetooth_qti_hearing_aid_audio_policy_configuration.xml

# Media codec software fallbacks
PRODUCT_COPY_FILES += \
frameworks/av/media/libstagefright/data/media_codecs_google_c2.xml:$(TARGET_COPY_OUT_VENDOR)/etc/media_codecs_google_c2.xml \
frameworks/av/media/libstagefright/data/media_codecs_google_c2_video.xml:$(TARGET_COPY_OUT_VENDOR)/etc/media_codecs_google_c2_video.xml \
frameworks/av/media/libstagefright/data/media_codecs_google_telephony.xml:$(TARGET_COPY_OUT_VENDOR)/etc/media_codecs_google_telephony.xml \
frameworks/av/media/libstagefright/data/media_codecs_google_video.xml:$(TARGET_COPY_OUT_VENDOR)/etc/media_codecs_google_video.xml \
frameworks/av/media/libstagefright/data/media_codecs_google_video_le.xml:$(TARGET_COPY_OUT_VENDOR)/etc/media_codecs_google_video_le.xml

# Dynamic partitions
PRODUCT_USE_DYNAMIC_PARTITIONS := true

# fastbootd
PRODUCT_PACKAGES += \
    android.hardware.fastboot@1.0-impl-mock \
    fastbootd

# Gatekeeper
PRODUCT_PACKAGES += \
    android.hardware.gatekeeper@1.0.vendor

# Health
PRODUCT_PACKAGES += \
    android.hardware.boot-service.qti \
    android.hardware.boot-service.qti.recovery \
    android.hardware.health-service.qti \
    android.hardware.health-service.qti_recovery \
    vendor.lineage.health-service.default

# Init
PRODUCT_PACKAGES += \
    tb321fu_vendor_firmware_mnt_placeholder \
    fstab.qcom \
    init.target.rc \
    libtb321fu_camera_sigpipe_guard \
    tb321fu_folio_init.rc \
    tb321fu_power_init.rc \
    tb321fu_wifi_init.rc \
    tb321fu_wifi_boot_enable_guard.sh \
    ueventd.qcom.rc \
    vndservicemanager

PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/init/fstab.qcom:$(TARGET_COPY_OUT_VENDOR_RAMDISK)/first_stage_ramdisk/fstab.qcom \
    $(LOCAL_PATH)/prebuilt/vendor_ramdisk/lib/modules/modules.load.recovery:$(TARGET_COPY_OUT_VENDOR_RAMDISK)/lib/modules/modules.load.recovery \
    $(LOCAL_PATH)/prebuilt/recovery/vendor/etc/charger_fw_fstab.qti:recovery/root/vendor/etc/charger_fw_fstab.qti \
    $(LOCAL_PATH)/init/init.recovery.qcom.rc:recovery/root/init.recovery.qcom.rc

# Early userspace still probes the legacy text linker config path during the
# /system/bin/init bootstrap handoff.  Keep the rootdir placeholder stubs in the
# normal system image so the bootstrap linker can fall back cleanly before
# /linkerconfig is generated.
PRODUCT_COPY_FILES += \
    system/core/rootdir/etc/ld.config.txt:$(TARGET_COPY_OUT_SYSTEM)/etc/ld.config.txt \
    system/core/rootdir/etc/ld.config.vndk_lite.txt:$(TARGET_COPY_OUT_SYSTEM)/etc/ld.config.vndk_lite.txt

PRODUCT_PACKAGES += \
    recovery_adsp_loader_dlkm_ko \
    recovery_gpr_dlkm_ko \
    recovery_q6_notifier_dlkm_ko \
    recovery_q6_pdr_dlkm_ko \
    recovery_snd_event_dlkm_ko \
    recovery_spf_core_dlkm_ko

# Keymaster / Keymint
PRODUCT_PACKAGES += \
    android.hardware.keymaster@4.1.vendor \
    android.hardware.security.keymint-V3-lnv \
    android.hardware.security.sharedsecret-V1-lnv \
    android.system.keystore2-V4-ndk.vendor

# Overlays
DEVICE_PACKAGE_OVERLAYS += \
    $(LOCAL_PATH)/overlay

PRODUCT_PACKAGES += \
    FrameworksResOverlayTB321FU \
    SettingsResOverlayTB321FU \
    WifiResOverlayTB321FU

PRODUCT_ENFORCE_RRO_TARGETS := *

# Partitions (required for build system)
PRODUCT_BUILD_ODM_IMAGE := true
PRODUCT_BUILD_SUPER_PARTITION := false
# Preserve the stock pvmfw partition. Normal development images do not flash
# pvmfw, and building a raw prebuilt pvmfw.img causes root vbmeta generation to
# fail when avbtool tries to include descriptors from the unsigned raw image.
PRODUCT_BUILD_PVMFW_IMAGE := false
# Package the BoardConfig-selected Stock DLKM images rather than rebuilding
# them from the Lineage output trees. They are tied to the preserved 6.1.68
# kernel generation and must remain present in A/B OTA super metadata.
PRODUCT_BUILD_SYSTEM_DLKM_IMAGE := false
PRODUCT_BUILD_VENDOR_DLKM_IMAGE := false

# Power
PRODUCT_PACKAGES += \
    android.hardware.power-service-qti

# Folio case
PRODUCT_PACKAGES += \
    tb321fu_hall_lid_bridge

# Properties
$(call inherit-product, $(LOCAL_PATH)/product.prop)

# QCOM hardware
PRODUCT_PACKAGES += \
    libqti_vndfwk_detect.vendor \
    libqti_vndfwk_detect_system

# Sensors
PRODUCT_PACKAGES += \
    android.hardware.sensors-service.multihal

# Shipping API level
PRODUCT_SHIPPING_API_LEVEL := 34

# Soong namespaces
PRODUCT_SOONG_NAMESPACES += \
    $(LOCAL_PATH) \
    hardware/qcom-caf/sm8650

# USB
PRODUCT_PACKAGES += \
    android.hardware.usb-service.qti \
    android.hardware.usb.gadget-service.qti \
    init.qcom.usb.rc \
    init.qcom.usb.sh

PRODUCT_SOONG_NAMESPACES += \
    vendor/qcom/opensource/usb/etc

PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.usb.host.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.usb.host.xml \
    frameworks/native/data/etc/android.hardware.usb.accessory.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.usb.accessory.xml

# Verified boot
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.software.verified_boot.xml:$(TARGET_COPY_OUT_PRODUCT)/etc/permissions/android.software.verified_boot.xml

# Stock-compatible software feature declarations
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.software.ipsec_tunnels.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.software.ipsec_tunnels.xml \
    frameworks/native/data/etc/android.software.midi.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.software.midi.xml

# Core hardware feature baseline.  Do not copy full handheld_core_hardware.xml:
# it declares android.software.telecom and currently watchdogs system_server
# through Telecom -> AudioSystem.listAudioPorts() during boot.
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/configs/tb321fu_core_hardware.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/tb321fu_core_hardware.xml

# Tablet software features
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.software.app_widgets.xml:$(TARGET_COPY_OUT_PRODUCT)/etc/permissions/android.software.app_widgets.xml

# Official MindTheGapps installs GmsCore into product, but its bundled default
# permissions do not grant GMS the nearby-device runtime permissions needed by
# FIDO hybrid authentication on data-preserving post-install login flows.
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/configs/default-permissions/default-permissions-tb321fu-gms.xml:$(TARGET_COPY_OUT_PRODUCT)/etc/default-permissions/default-permissions-tb321fu-gms.xml

# Official MindTheGapps installs Google SetupWizard into system_ext. On an
# unprovisioned first-boot flow, Settings' exported Wi-Fi dialog returns the
# selected Wi-Fi configuration to its caller only when that caller has
# ACCESS_FINE_LOCATION. Grant that one runtime permission up front so the
# "Connect to Wi-Fi" page can save/connect the network during setup.
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/configs/default-permissions/default-permissions-tb321fu-google-setupwizard.xml:$(TARGET_COPY_OUT_PRODUCT)/etc/default-permissions/default-permissions-tb321fu-google-setupwizard.xml

# Keep the device-owned Google compatibility policy alongside the privileged
# apps installed into product by the official MindTheGapps package. These files
# were carried across the TB321FU-to-kirby tree migration but their packaging
# entries were lost, leaving updated Play/GMS processes without their original
# privileged grants and framework exemptions.
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/configs/permissions/privapp-permissions-tb321fu-google.xml:$(TARGET_COPY_OUT_PRODUCT)/etc/permissions/privapp-permissions-tb321fu-google.xml \
    $(LOCAL_PATH)/configs/sysconfig/tb321fu-gms-app-data-isolation.xml:$(TARGET_COPY_OUT_PRODUCT)/etc/sysconfig/tb321fu-gms-app-data-isolation.xml \
    $(LOCAL_PATH)/configs/sysconfig/tb321fu-google-play-exemptions.xml:$(TARGET_COPY_OUT_PRODUCT)/etc/sysconfig/tb321fu-google-play-exemptions.xml

# Vibrator — service binary comes from vendor blobs (Phase 2)
# android.hardware.vibrator-service.lenovo

# Touchscreen
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.touchscreen.multitouch.jazzhand.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.touchscreen.multitouch.jazzhand.xml \
    $(LOCAL_PATH)/input/NVTCapacitivePen.idc:$(TARGET_COPY_OUT_VENDOR)/usr/idc/NVTCapacitivePen.idc \
    $(LOCAL_PATH)/input/NVTCapacitiveTouchScreen.idc:$(TARGET_COPY_OUT_VENDOR)/usr/idc/NVTCapacitiveTouchScreen.idc

# WiFi
PRODUCT_PACKAGES += \
    android.hardware.wifi-service \
    hostapd \
    wpa_supplicant \
    wpa_supplicant.conf

PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.wifi.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.wifi.xml \
    frameworks/native/data/etc/android.hardware.wifi.direct.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.wifi.direct.xml \
    frameworks/native/data/etc/android.hardware.wifi.passpoint.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.wifi.passpoint.xml \
    $(LOCAL_PATH)/configs/wifi/WCNSS_qcom_cfg.ini:$(TARGET_COPY_OUT_VENDOR)/etc/wifi/WCNSS_qcom_cfg.ini \
    $(LOCAL_PATH)/configs/wifi/wpa_supplicant_overlay.conf:$(TARGET_COPY_OUT_VENDOR)/etc/wifi/wpa_supplicant_overlay.conf

# Preserve the M8.909 playback payload set while the secure-exit target guard is validated.
TB321FU_PRIME_M8909_REPLAY := true

# Inherit vendor blobs (populated in PHASE 2)
$(call inherit-product, vendor/lenovo/kirby/kirby-vendor.mk)
$(call inherit-product, vendor/lenovo/kirby/audio/audio-vendor.mk)
