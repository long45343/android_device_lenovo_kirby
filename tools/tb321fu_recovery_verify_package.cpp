/*
 * Copyright (C) 2026 The LineageOS Project
 *
 * SPDX-License-Identifier: Apache-2.0
 */

#include <cstdlib>
#include <iostream>
#include <memory>
#include <string>
#include <vector>

#include <android-base/logging.h>

#include "otautil/package.h"
#include "otautil/verifier.h"

int main(int argc, char **argv) {
  android::base::InitLogging(argv, android::base::StderrLogger);

  if (argc != 3) {
    std::cerr << "usage: " << argv[0] << " OTA_ZIP RECOVERY_OTACERTS_ZIP\n";
    return EXIT_FAILURE;
  }

  const std::string package_path = argv[1];
  const std::string certificate_zip_path = argv[2];

  auto package = Package::CreateFilePackage(package_path, nullptr);
  if (package == nullptr) {
    std::cerr << "package_open=failed\n";
    return EXIT_FAILURE;
  }

  std::vector<Certificate> keys = LoadKeysFromZipfile(certificate_zip_path);
  std::cout << "package_path=" << package_path << "\n";
  std::cout << "package_size=" << package->GetPackageSize() << "\n";
  std::cout << "recovery_otacerts_path=" << certificate_zip_path << "\n";
  std::cout << "certificate_count=" << keys.size() << "\n";
  if (keys.empty()) {
    std::cout << "verification_result=no_certificates\n";
    return EXIT_FAILURE;
  }

  const int result = verify_file(package.get(), keys);
  std::cout << "verify_file_return=" << result << "\n";
  if (result != VERIFY_SUCCESS) {
    std::cout << "verification_result=failure\n";
    return EXIT_FAILURE;
  }

  std::cout << "verification_result=success\n";
  return EXIT_SUCCESS;
}
