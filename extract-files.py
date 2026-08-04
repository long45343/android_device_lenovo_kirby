#!/usr/bin/env -S PYTHONPATH=../../../tools/extract-utils python3
#
# SPDX-FileCopyrightText: 2024-2026 The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
#

from extract_utils.fixups_blob import (
    blob_fixup,
    blob_fixups_user_type,
)
from extract_utils.fixups_lib import (
    lib_fixups,
    lib_fixups_user_type,
)
from extract_utils.main import (
    ExtractUtils,
    ExtractUtilsModule,
)

namespace_imports = [
    'device/lenovo/kirby',
    'hardware/qcom-caf/sm8650',
    'hardware/qcom-caf/wlan',
    'vendor/qcom/opensource/commonsys/display',
    'vendor/qcom/opensource/commonsys-intf/display',
    'vendor/qcom/opensource/dataservices',
]

def lib_fixup_vendor_suffix(lib: str, partition: str, *args, **kwargs):
    return f'{lib}_{partition}' if partition == 'vendor' else None

lib_fixups: lib_fixups_user_type = {
    **lib_fixups,
    (
        'com.qualcomm.qti.dpm.api@1.0',
        'vendor.qti.diaghal@1.0',
        'vendor.qti.hardware.dpmaidlservice-V1-ndk',
        'vendor.qti.hardware.dpmservice@1.0',
        'vendor.qti.hardware.qccsyshal@1.0',
        'vendor.qti.hardware.qccsyshal@1.1',
        'vendor.qti.hardware.qccsyshal@1.2',
        'vendor.qti.hardware.wifidisplaysession@1.0',
        'vendor.qti.qccvndhal_aidl-V1-ndk',
    ): lib_fixup_vendor_suffix,
}

blob_fixups: blob_fixups_user_type = {
    (
        'vendor/bin/hw/android.hardware.security.keymint-service-qti',
        'vendor/bin/hw/android.hardware.security.keymint-service-spu-qti',
        'vendor/lib64/android.hardware.security.keymint-V2-lnv.so',
        'vendor/lib64/android.hardware.security.keymint-V3-lnv.so',
        'vendor/lib64/android.hardware.security.rkp-V3-lnv.so',
        'vendor/lib64/android.hardware.security.secureclock-V1-lnv.so',
        'vendor/lib64/android.hardware.security.sharedsecret-V1-lnv.so',
        'vendor/lib64/android.hardware.security.sharedsecret-V2-lnv.so',
        'vendor/lib64/libqtikeymint.so',
        'vendor/lib64/libspukeymint.so',
        'vendor/lib64/libspukeymintprovision.so',
    ): blob_fixup()
        .binary_regex_replace(b'-ndk\\.so', b'-lnv.so'),
    'vendor/bin/hw/vendor.dolby.media.c2@1.0-service': blob_fixup()
        .replace_needed(
            'android.hardware.media.c2@1.0.so',
            'android.hardware.media.c2@1.0.dolby.so'
        )
        .replace_needed('libcodec2_hidl@1.0.so', 'libcodec2_hidl@1.0.dolby.so')
        .remove_needed('libcodec2_hidl@1.1.so')
        .remove_needed('libcodec2_hidl@1.2.so'),
    'vendor/bin/hw/vendor.dolby.media.c2@1.0-service-vision': blob_fixup()
        .replace_needed(
            'android.hardware.media.c2@1.0.so',
            'android.hardware.media.c2@1.0.dolby.so'
        )
        .replace_needed('libcodec2_hidl@1.0.so', 'libcodec2_hidl@1.0.dolby.so'),
    'vendor/bin/hw/vendor.qti.media.c2audio@1.0-service': blob_fixup()
        .replace_needed(
            'android.hardware.media.c2@1.0.so',
            'android.hardware.media.c2@1.0.dolby.so'
        )
        .replace_needed('libcodec2_hidl@1.0.so', 'libcodec2_hidl@1.0.dolby.so'),
    'vendor/bin/hw/vendor.qti.media.c2@1.0-service': blob_fixup()
        .replace_needed(
            'android.hardware.media.c2@1.2.so',
            'android.hardware.media.c2@1.2.qti.so'
        )
        .replace_needed('libcodec2_hidl@1.2.so', 'libcodec2_hidl@1.2.qti.so'),
    'vendor/bin/hw/vendor.qti.camera.provider-service_64': blob_fixup()
        .add_needed('libtb321fu_camera_sigpipe_guard.so'),
    (
        'vendor/bin/qcc-vendor',
        'vendor/bin/qms',
        'vendor/lib64/libcne.so',
        'vendor/lib64/libqcc_sdk.so',
        'vendor/lib64/libqms_client.so',
    ): blob_fixup()
        .add_needed('libbinder_shim.so'),
    (
        'vendor/etc/media_codecs_pineapple.xml',
    ): blob_fixup()
        .regex_replace('.*media_codecs_(google_audio|google_c2|google_telephony|google_video|vendor_audio).*\n', ''),
    'vendor/etc/seccomp_policy/gnss@2.0-qsap-location.policy': blob_fixup()
        .add_line_if_missing('sched_get_priority_min: 1')
        .add_line_if_missing('sched_get_priority_max: 1'),
    'vendor/etc/init/vendor.dpmd.rc': blob_fixup()
        .regex_replace(
            r'(service\s+vendor\.dpmd\s+/vendor/bin/vendor\.dpmd\s*\n)',
            r'\1    user root\n'
        ),
    'vendor/etc/init/nicmd.rc': blob_fixup()
        .regex_replace(
            r'(service\s+vendor\.nicmd\s+/system/vendor/bin/nicmd\s*\n\s*class\s+main)',
            r'\1\n    user root\n    group root'
        ),
    'vendor/etc/init/hw/init.qcom.rc': blob_fixup()
        .regex_replace(
            r'\nservice qti-testscripts /system/bin/sh /product/etc/init\.qcom\.testscripts\.sh\n'
            r'    class late_start\n'
            r'    user root\n'
            r'    disabled\n'
            r'    oneshot\n'
            r'    seclabel u:r:qti-testscripts:s0\n\n',
            '\n'
        )
        .regex_replace(r'\n    start qti-testscripts(?=\n)', ''),
    'vendor/etc/init/vendor.dolby.media.c2@1.0-service.rc': blob_fixup()
        .regex_replace(
            r'\n\s*interface android\.hardware\.media\.c2@1\.0::IComponentStore default9'
            r'\n\s*disabled',
            ''
        ),
    'vendor/etc/vintf/manifest/c2_manifest_vendor.xml': blob_fixup()
        .regex_replace(
            r'(?s)\A(?!.*IComponentStore/dolby)(.*?)(\s*</hal>)',
            r'\1\n        <fqname>@1.0::IComponentStore/dolby</fqname>\2'
        ),
    'vendor/lib64/android.hardware.media.c2@1.0.dolby.so': blob_fixup()
        .fix_soname(),
    'vendor/lib64/android.hardware.media.c2@1.0.qti.so': blob_fixup()
        .fix_soname(),
    'vendor/lib64/android.hardware.media.c2@1.1.qti.so': blob_fixup()
        .replace_needed(
            'android.hardware.media.c2@1.0.so',
            'android.hardware.media.c2@1.0.qti.so'
        )
        .fix_soname(),
    'vendor/lib64/android.hardware.media.c2@1.2.qti.so': blob_fixup()
        .replace_needed(
            'android.hardware.media.c2@1.0.so',
            'android.hardware.media.c2@1.0.qti.so'
        )
        .replace_needed(
            'android.hardware.media.c2@1.1.so',
            'android.hardware.media.c2@1.1.qti.so'
        )
        .fix_soname(),
    'vendor/lib64/c2.dolby.store.so': blob_fixup()
        .replace_needed(
            'android.hardware.media.c2@1.0.so',
            'android.hardware.media.c2@1.0.dolby.so'
        )
        .replace_needed('libcodec2_hidl@1.0.so', 'libcodec2_hidl@1.0.dolby.so'),
    (
        'vendor/lib64/c2.dolby.client.so',
        'vendor/lib64/c2.dolby.hevc.dec.so',
        'vendor/lib64/c2.dolby.hevc.sec.dec.so',
        'vendor/lib64/libdolbydecoderprocessor.so',
    ): blob_fixup()
        .replace_needed(
            'android.hardware.media.c2@1.0.so',
            'android.hardware.media.c2@1.0.dolby.so'
        )
        .replace_needed('libcodec2_hidl@1.0.so', 'libcodec2_hidl@1.0.dolby.so'),
    'vendor/lib64/libcodec2_hidl@1.0.dolby.so': blob_fixup()
        .replace_needed(
            'android.hardware.media.c2@1.0.so',
            'android.hardware.media.c2@1.0.dolby.so'
        )
        .fix_soname(),
    'vendor/lib64/libcodec2_hidl@1.0.qti.so': blob_fixup()
        .replace_needed(
            'android.hardware.media.c2@1.0.so',
            'android.hardware.media.c2@1.0.qti.so'
        )
        .fix_soname(),
    'vendor/lib64/libcodec2_hidl@1.1.qti.so': blob_fixup()
        .replace_needed(
            'android.hardware.media.c2@1.0.so',
            'android.hardware.media.c2@1.0.qti.so'
        )
        .replace_needed(
            'android.hardware.media.c2@1.1.so',
            'android.hardware.media.c2@1.1.qti.so'
        )
        .replace_needed('libcodec2_hidl@1.0.so', 'libcodec2_hidl@1.0.qti.so')
        .fix_soname(),
    'vendor/lib64/libcodec2_hidl@1.2.qti.so': blob_fixup()
        .replace_needed(
            'android.hardware.media.c2@1.0.so',
            'android.hardware.media.c2@1.0.qti.so'
        )
        .replace_needed(
            'android.hardware.media.c2@1.1.so',
            'android.hardware.media.c2@1.1.qti.so'
        )
        .replace_needed(
            'android.hardware.media.c2@1.2.so',
            'android.hardware.media.c2@1.2.qti.so'
        )
        .replace_needed('libcodec2_hidl@1.0.so', 'libcodec2_hidl@1.0.qti.so')
        .replace_needed('libcodec2_hidl@1.1.so', 'libcodec2_hidl@1.1.qti.so')
        .fix_soname(),
    'vendor/lib64/vendor.libdpmframework.so': blob_fixup()
        .add_needed('libbinder_shim.so')
        .add_needed('libhidlbase_shim.so'),
    'vendor/lib64/libqcodec2_core.so': blob_fixup()
        .add_needed('libcodec2_shim.so'),
    'vendor/lib64/libsnapdragoncolor-manager.so': blob_fixup()
        .replace_needed('libtinyxml2.so', 'libtxml2stk.so'),
    'vendor/lib64/libtxml2stk.so': blob_fixup()
        .fix_soname(),
    (
        'vendor/lib64/libVoiceSdk.so',
        'vendor/lib64/libcapiv2uvvendor.so',
        'vendor/lib64/liblistensoundmodel2vendor.so',
    ): blob_fixup()
        .replace_needed('libtensorflowlite_c.so', 'libtensorflowlite_c_vendor.so'),
}  # fmt: skip

module = ExtractUtilsModule(
    'kirby',
    'lenovo',
    blob_fixups=blob_fixups,
    lib_fixups=lib_fixups,
    namespace_imports=namespace_imports,
)

if __name__ == '__main__':
    utils = ExtractUtils.device(module)
    utils.run()
