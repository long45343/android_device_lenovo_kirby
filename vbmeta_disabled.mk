# Copyright (C) 2026 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#
# TB321FU canonical boot-chain export rule
#
# Problem background
# ------------------
# The Makefile build path for chained vbmeta images (build-chained-vbmeta-image)
# populates BOARD_AVB_MAKE_VBMETA_SYSTEM_IMAGE_ARGS via the ROLLBACK_INDEX block
# in build/make/core/Makefile.  Until the rollback_index_location block was added
# (this tree's build/make commit 0c33a69a21 + the companion Makefile patch),
# avbtool silently defaulted rollback_index_location to 0 for the loose-root
# vbmeta_system.img, while add_img_to_target_files rebuilds the IMAGES/
# artifact with the correct location (2) because common.BuildVBMeta reads
# avb_vbmeta_system_rollback_index_location from misc_info.
#
# Additionally, the runtime flashing workflow was pulling a mixed set of
# PRODUCT_OUT images. Some of them were stale or structurally different from
# the packaged target_files IMAGES/ outputs that the releasetools path had
# already corrected.
#
# Fix
# ---
# Treat target_files IMAGES/ as the canonical source for the boot-chain images
# used during bring-up review, then sync the corresponding PRODUCT_OUT helper
# images from that canonical source as part of a normal `m` / `droidcore`
# build. This neutralizes stale loose-root artifacts and keeps the historical
# helper vbmeta_system_disabled.img aligned with the canonical vbmeta_system.img.

ifdef BOARD_AVB_VBMETA_SYSTEM

TB321FU_CANONICAL_BOOTCHAIN_IMAGES := \
    dtbo.img \
    init_boot.img \
    recovery.img \
    vbmeta.img \
    vbmeta_system.img \
    vendor_boot.img

TB321FU_TARGET_FILES_DIR := $(patsubst %.zip.list,%,$(BUILT_TARGET_FILES_DIR))
INSTALLED_VBMETA_SYSTEM_DISABLED_TARGET := $(PRODUCT_OUT)/vbmeta_system_disabled.img

.PHONY: tb321fu-canonical-bootchain-images
tb321fu-canonical-bootchain-images: $(BUILT_TARGET_FILES_DIR)
	@echo "Syncing TB321FU canonical boot-chain artifacts from target_files IMAGES/"
	$(hide) for img in $(TB321FU_CANONICAL_BOOTCHAIN_IMAGES); do \
		cp -f $(TB321FU_TARGET_FILES_DIR)/IMAGES/$$img $(PRODUCT_OUT)/$$img; \
	done
	$(hide) cp -f $(PRODUCT_OUT)/vbmeta_system.img $(INSTALLED_VBMETA_SYSTEM_DISABLED_TARGET)

# Hook into the normal image build so `m` refreshes the canonical helper set.
droidcore: tb321fu-canonical-bootchain-images

endif # BOARD_AVB_VBMETA_SYSTEM
