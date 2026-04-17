/*
 * Copyright (C) 2026 The LineageOS Project
 *
 * SPDX-License-Identifier: Apache-2.0
 */

#include "recovery_ui/device.h"
#include "recovery_ui/screen_ui.h"

Device* make_device() {
  return new Device(new ScreenRecoveryUI);
}
