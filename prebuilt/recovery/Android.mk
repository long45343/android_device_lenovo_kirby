LOCAL_PATH := $(call my-dir)

include $(CLEAR_VARS)
LOCAL_MODULE := recovery_adsp_loader_dlkm_ko
LOCAL_MODULE_CLASS := ETC
LOCAL_MODULE_PATH := $(TARGET_RECOVERY_ROOT_OUT)/vendor/lib/modules
LOCAL_MODULE_STEM := adsp_loader_dlkm.ko
LOCAL_SRC_FILES := vendor/lib/modules/adsp_loader_dlkm.ko
LOCAL_CHECK_ELF_FILES := false
LOCAL_MODULE_TAGS := optional
include $(BUILD_PREBUILT)

include $(CLEAR_VARS)
LOCAL_MODULE := recovery_gpr_dlkm_ko
LOCAL_MODULE_CLASS := ETC
LOCAL_MODULE_PATH := $(TARGET_RECOVERY_ROOT_OUT)/vendor/lib/modules
LOCAL_MODULE_STEM := gpr_dlkm.ko
LOCAL_SRC_FILES := vendor/lib/modules/gpr_dlkm.ko
LOCAL_CHECK_ELF_FILES := false
LOCAL_MODULE_TAGS := optional
include $(BUILD_PREBUILT)

include $(CLEAR_VARS)
LOCAL_MODULE := recovery_q6_notifier_dlkm_ko
LOCAL_MODULE_CLASS := ETC
LOCAL_MODULE_PATH := $(TARGET_RECOVERY_ROOT_OUT)/vendor/lib/modules
LOCAL_MODULE_STEM := q6_notifier_dlkm.ko
LOCAL_SRC_FILES := vendor/lib/modules/q6_notifier_dlkm.ko
LOCAL_CHECK_ELF_FILES := false
LOCAL_MODULE_TAGS := optional
include $(BUILD_PREBUILT)

include $(CLEAR_VARS)
LOCAL_MODULE := recovery_q6_pdr_dlkm_ko
LOCAL_MODULE_CLASS := ETC
LOCAL_MODULE_PATH := $(TARGET_RECOVERY_ROOT_OUT)/vendor/lib/modules
LOCAL_MODULE_STEM := q6_pdr_dlkm.ko
LOCAL_SRC_FILES := vendor/lib/modules/q6_pdr_dlkm.ko
LOCAL_CHECK_ELF_FILES := false
LOCAL_MODULE_TAGS := optional
include $(BUILD_PREBUILT)

include $(CLEAR_VARS)
LOCAL_MODULE := recovery_snd_event_dlkm_ko
LOCAL_MODULE_CLASS := ETC
LOCAL_MODULE_PATH := $(TARGET_RECOVERY_ROOT_OUT)/vendor/lib/modules
LOCAL_MODULE_STEM := snd_event_dlkm.ko
LOCAL_SRC_FILES := vendor/lib/modules/snd_event_dlkm.ko
LOCAL_CHECK_ELF_FILES := false
LOCAL_MODULE_TAGS := optional
include $(BUILD_PREBUILT)

include $(CLEAR_VARS)
LOCAL_MODULE := recovery_spf_core_dlkm_ko
LOCAL_MODULE_CLASS := ETC
LOCAL_MODULE_PATH := $(TARGET_RECOVERY_ROOT_OUT)/vendor/lib/modules
LOCAL_MODULE_STEM := spf_core_dlkm.ko
LOCAL_SRC_FILES := vendor/lib/modules/spf_core_dlkm.ko
LOCAL_CHECK_ELF_FILES := false
LOCAL_MODULE_TAGS := optional
include $(BUILD_PREBUILT)
