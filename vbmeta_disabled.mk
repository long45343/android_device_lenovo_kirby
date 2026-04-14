# Copyright (C) 2026 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#
# TB321FU vbmeta_system_disabled.img canonical-export rule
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
# Additionally, vbmeta_system_disabled.img was previously created ad-hoc
# (not tracked by any build rule), causing stale digests and wrong location.
#
# Fix
# ---
# After INSTALLED_VBMETA_SYSTEMIMAGE_TARGET is built with the now-correct
# --rollback_index_location 2 argument, we copy it to
# vbmeta_system_disabled.img.  Both images carry --flags 3 (verification +
# hashtree disabled), so they are functionally identical for development
# flashing.  This rule ensures the disabled variant is always in sync with
# the canonical build output.

ifdef BOARD_AVB_VBMETA_SYSTEM

INSTALLED_VBMETA_SYSTEM_DISABLED_TARGET := $(PRODUCT_OUT)/vbmeta_system_disabled.img

$(INSTALLED_VBMETA_SYSTEM_DISABLED_TARGET): $(INSTALLED_VBMETA_SYSTEMIMAGE_TARGET)
	@echo "Syncing canonical vbmeta_system_disabled.img from vbmeta_system.img"
	$(hide) cp -f $< $@

# Hook into the normal image build so `m` produces the disabled variant too.
droidcore: $(INSTALLED_VBMETA_SYSTEM_DISABLED_TARGET)

endif # BOARD_AVB_VBMETA_SYSTEM
