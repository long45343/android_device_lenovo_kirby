LOCAL_PATH := $(call my-dir)

include $(CLEAR_VARS)
LOCAL_MODULE := tb321fu_vendor_firmware_mnt_placeholder
LOCAL_MODULE_CLASS := ETC
LOCAL_MODULE_PATH := $(TARGET_OUT_VENDOR)/firmware_mnt
LOCAL_MODULE_STEM := .placeholder
LOCAL_SRC_FILES := configs/mountpoint_placeholder
LOCAL_MODULE_TAGS := optional
include $(BUILD_PREBUILT)

include $(LOCAL_PATH)/prebuilt/recovery/Android.mk
