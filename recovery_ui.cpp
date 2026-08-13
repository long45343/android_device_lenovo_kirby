/*
 * Copyright (C) 2026 The LineageOS Project
 *
 * SPDX-License-Identifier: Apache-2.0
 */

#include "recovery_ui/device.h"
#include "recovery_ui/screen_ui.h"

#include <errno.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <unistd.h>

#include <android-base/logging.h>
#include <android-base/properties.h>
#include <selinux/android.h>

namespace {

constexpr char kMetadataBlockDevice[] = "/dev/block/by-name/metadata";
constexpr char kMetadataMountPoint[] = "/metadata";
constexpr gid_t kAndroidSystemGid = 1000;

bool PrepareMetadataForOta(RecoveryUI* ui) {
  if (mount(kMetadataBlockDevice, kMetadataMountPoint, "f2fs",
            MS_NOATIME | MS_NOSUID | MS_NODEV, "discard") != 0 &&
      errno != EBUSY) {
    PLOG(ERROR) << "Failed to mount " << kMetadataMountPoint;
    ui->Print("Failed to mount /metadata for A/B OTA.\n");
    return false;
  }

  for (const char* path : {"/metadata/ota", "/metadata/ota/snapshots"}) {
    if (mkdir(path, 0750) != 0 && errno != EEXIST) {
      PLOG(ERROR) << "Failed to create " << path;
      ui->Print("Failed to create %s.\n", path);
      return false;
    }
    if (chown(path, 0, kAndroidSystemGid) != 0 || chmod(path, 0750) != 0) {
      PLOG(ERROR) << "Failed to set ownership or mode on " << path;
      ui->Print("Failed to prepare %s.\n", path);
      return false;
    }
  }

  // Label only the paths owned by this callback. A recursive restorecon also
  // writes security.sehash digests and would require unrelated setattr access
  // to the metadata root. Keep the relabel operation top-down so realpath()
  // can traverse the root after its context changes.
  for (const char* path : {kMetadataMountPoint, "/metadata/ota",
                           "/metadata/ota/snapshots"}) {
    if (selinux_android_restorecon(path, 0) != 0) {
      PLOG(ERROR) << "Failed to label " << path;
      ui->Print("Failed to label %s.\n", path);
      return false;
    }
  }

  sync();
  ui->Print("Prepared /metadata/ota for A/B sideload.\n");
  return true;
}

}  // namespace

class KirbyRecoveryDevice : public Device {
 public:
  explicit KirbyRecoveryDevice(RecoveryUI* ui)
      : Device(ui),
        adb_enabled_(!android::base::GetBoolProperty("ro.adb.secure.recovery", true)) {}

  Device::BuiltinAction InvokeMenuItem(size_t menu_position) override {
    Device::BuiltinAction action = Device::InvokeMenuItem(menu_position);
    // TB321FU has no supported removable-storage update lane. Enter minadbd
    // sideload directly so Apply update is the only physical action required;
    // the separate Enable ADB action remains limited to the diagnostic shell.
    if (action == Device::APPLY_UPDATE) {
      return Device::APPLY_ADB_SIDELOAD;
    }
    if (action == Device::ENABLE_ADB) {
      adb_enabled_ = true;
    }
    return action;
  }

  void RemoveMenuItemForAction(Device::BuiltinAction action) override {
    // Keep Lineage Recovery's physical-presence ADB switch available on user
    // builds. The built-in action disables Recovery ADB authentication only
    // for the current boot and then removes itself from the menu.
    if (action == Device::ENABLE_ADB && !adb_enabled_) {
      return;
    }
    Device::RemoveMenuItemForAction(action);
  }

  bool PostWipeData() override {
    return PrepareMetadataForOta(GetUI());
  }

 private:
  bool adb_enabled_ = false;
};

Device* make_device() {
  return new KirbyRecoveryDevice(new ScreenRecoveryUI);
}
