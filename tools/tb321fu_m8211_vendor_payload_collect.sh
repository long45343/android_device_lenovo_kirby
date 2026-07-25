#!/usr/bin/env bash
set -euo pipefail

serial="${1:-HA2C5K1V}"
out="${2:-/tmp/tb321fu_m8211_vendor_payload_$(date +%Y%m%d_%H%M%S)}"

mkdir -p "$out"

adb_s() {
  adb -s "$serial" "$@"
}

shell() {
  local name="$1"
  shift
  adb_s shell "$@" >"$out/$name.txt" 2>&1 || true
}

adb_s wait-for-device

adb_s get-state >"$out/adb_state.txt" 2>&1 || true
shell getprop getprop
shell boot_completed getprop sys.boot_completed
shell package_features pm list features
shell package_feature_checks "for f in android.hardware.usb.host android.hardware.usb.accessory android.hardware.bluetooth android.hardware.bluetooth_le android.hardware.location android.hardware.location.network android.hardware.sensor.stepcounter android.hardware.sensor.stepdetector android.hardware.sensor.dynamic.head_tracker; do echo \"== \$f ==\"; pm has-feature \"\$f\"; done"
shell service_list service list
shell init_services "getprop | grep -Ei 'init\\.svc\\.(android\\.hardware\\.(drm|cas|usb|thermal)|vendor\\.qti\\.camera|vendor\\.qsap|vendor\\.qti\\.hardware|vendor\\.thermal|thermal-engine|perf2|media|audioserver|bluetooth|dolby|dms|dvs|ipacm)' | sort"
shell process_focus "ps -A -o USER,PID,PPID,NAME,ARGS | grep -Ei 'perf2|thermal-engine|thermal-service|usb-service|usb.gadget|drm-service|cas-service|widevine|camera|media.codec|audioserver|bluetooth|dolby|dms|dvs|ipacm|gnss|location' | grep -v grep || true"
shell vendor_payload_files "for f in \
  /vendor/apex/com.google.android.widevine.nonupdatable.apex \
  /vendor/bin/hw/vendor.qti.hardware.perf2-hal-service \
  /vendor/bin/thermal-engine-v2 \
  /vendor/bin/hw/android.hardware.usb-service.qti \
  /vendor/bin/hw/android.hardware.usb.gadget-service.qti \
  /vendor/bin/hw/android.hardware.drm-service.clearkey \
  /vendor/etc/perf/perfboostsconfig.xml \
  /vendor/etc/perf/targetconfig.xml \
  /vendor/etc/thermal_user_case.conf \
  /vendor/etc/thermal-engine_cpu_4.conf \
  /vendor/etc/thermal-engine_gpu_1.conf \
  /vendor/etc/usb_compositions.conf \
  /vendor/etc/qvr/qvr_usb_device_list.txt \
  /vendor/etc/xtwifi.conf \
  /vendor/etc/dolby/dax-default.xml \
  /vendor/etc/dolby_vision.cfg \
  /vendor/etc/clstc_config_library.xml \
  /vendor/etc/IPACM_cfg.xml \
  /vendor/etc/IPACM_Filter_cfg.xml \
  /vendor/etc/init/dms-service.rc \
  /vendor/etc/init/dvs-aidl-service.rc \
  /vendor/etc/init/ipacm.rc \
  /vendor/etc/init/ipacm-diag.rc \
  /vendor/etc/init/vendor.dolby.media.c2@1.0-service.rc \
  /vendor/etc/init/vendor.dolby.media.c2@1.0-service-vision.rc \
  /vendor/etc/media_pineapple/video_system_specs.json \
  /vendor/etc/backend_conf.xml \
  /vendor/bin/ipacm \
  /vendor/bin/ipacm-diag \
  /vendor/bin/hw/vendor.dolby.media.c2@1.0-service \
  /vendor/bin/hw/vendor.dolby.media.c2@1.0-service-vision \
  /vendor/bin/hw/vendor.dolby.dms.service \
  /vendor/bin/hw/dvs-aidl-service \
  /vendor/lib64/android.hardware.drm-V1-ndk.so \
  /vendor/lib64/android.hardware.tetheroffload-V1-ndk.so \
  /vendor/lib64/android.hardware.usb-V1-ndk.so \
  /vendor/lib64/android.hardware.usb.gadget-V1-ndk.so \
  /vendor/lib64/android.hardware.thermal-V1-ndk.so \
  /vendor/lib64/c2.dolby.client.so \
  /vendor/lib64/c2.dolby.hevc.dec.so \
  /vendor/lib64/c2.dolby.hevc.sec.dec.so \
  /vendor/lib64/c2.dolby.store.so \
  /vendor/lib64/libclstc_tm.so \
  /vendor/lib64/libclstc_algorithm_adapter.so \
  /vendor/lib64/libclstc_gcp_adapter.so \
  /vendor/lib64/libcodec2_soft_common.so \
  /vendor/lib64/libcodec2_store_dolby.so \
  /vendor/lib64/libcpion.so \
  /vendor/lib64/libdapparamstorage.so \
  /vendor/lib64/libdlbdsservice.so \
  /vendor/lib64/libdmshal.so \
  /vendor/lib64/libdolbydecoderprocessor.so \
  /vendor/lib64/libsensorndkbridge.so \
  /vendor/lib64/liboemcrypto.so \
  /vendor/lib64/libqti-perfd-client.so \
  /vendor/lib64/libperfconfig.so \
  /vendor/lib64/libperfgluelayer.so \
  /vendor/lib64/libq-perflog.so \
  /vendor/lib64/libqti-util.so \
  /vendor/lib64/libstagefright_bufferpool@2.0.1.so \
  /vendor/lib64/libipanat.so \
  /vendor/lib64/libnetfilter_conntrack.so \
  /vendor/lib64/libnfnetlink.so \
  /vendor/lib64/liboffloadhal.so \
  /vendor/lib64/libtrustedapploader.so \
  /vendor/lib64/libsdsprpc.so \
  /vendor/lib64/libintervmipc.so \
  /vendor/lib64/libvmfilexfer.so \
  /vendor/lib64/libtestutils.so \
  /vendor/lib64/vendor.dolby.dms-V1-ndk.so \
  /vendor/lib64/vendor.dolby.dvs-V1-ndk.so \
  /vendor/lib64/vendor.dolby.hardware.dms@2.0.so \
  /vendor/lib64/liblmthermallistner.so; do echo \"== \$f ==\"; ls -lZ \"\$f\" 2>&1 || true; done"
shell vendor_manifest_focus "for f in /vendor/etc/vintf/manifest/vendor.qti.hardware.perf2.xml /vendor/etc/vintf/manifest/android.hardware.thermal-service.qti.xml /vendor/etc/vintf/manifest/android.hardware.usb-service.qti.xml /vendor/etc/vintf/manifest/android.hardware.usb.gadget-service.qti.xml /vendor/etc/vintf/manifest/android.hardware.drm-service.xml /vendor/etc/vintf/manifest/android.hardware.cas-service.xml /vendor/etc/vintf/manifest/dms-service.xml /vendor/etc/vintf/manifest/dvs-aidl-service.xml /vendor/etc/vintf/manifest/vendor.dolby.media.c2@1.0-service.xml /vendor/etc/vintf/manifest/vendor.dolby.hardware.dms.xml; do echo \"== \$f ==\"; sed -n '1,120p' \"\$f\" 2>&1 || true; done"
shell media_camera dumpsys media.camera
shell media_drm dumpsys media.drm
shell drm_services "service list | grep -Ei 'drm|cas|widevine' || true"
shell audio dumpsys audio
shell media_audio_policy dumpsys media.audio_policy
shell bluetooth dumpsys bluetooth_manager
shell location dumpsys location
shell usb dumpsys usb
shell usb_state "for d in /sys/class/typec /sys/class/udc /config/usb_gadget /sys/class/power_supply; do echo \"== \$d ==\"; find \"\$d\" -maxdepth 3 -type f 2>/dev/null | sort | while read p; do case \"\$p\" in */uevent|*/state|*/status|*/current_role|*/data_role|*/power_role|*/online|*/present|*/type|*/function|*/functions|*/idVendor|*/idProduct|*/UDC) echo \"-- \$p\"; cat \"\$p\" 2>/dev/null || true;; esac; done; done"
shell thermal dumpsys thermalservice
shell thermal_files "for f in /vendor/etc/thermal_user_case.conf /vendor/etc/thermal-engine.conf /vendor/etc/thermal-engine_cpu_0.conf /vendor/etc/thermal-engine_cpu_4.conf /vendor/etc/thermal-engine_gpu_1.conf /vendor/etc/thermal-engine_battery_3.conf /vendor/etc/thermal-engine_sensor_0.conf; do echo \"== \$f ==\"; ls -lZ \"\$f\" 2>&1 || true; sed -n '1,80p' \"\$f\" 2>/dev/null || true; done"
shell perf_state "service list | grep -Ei 'perf|vendor.qti.hardware.perf2' || true; getprop | grep -Ei 'perf|lmk|vendor.debug.enable|vendor.enable|vendor.prekill|vendor.appcompact|vendor.iop' | sort || true"
shell ipacm_state "getprop | grep -Ei 'ipacm|tether|offload' | sort || true; service list | grep -Ei 'tether|offload|ipacm' || true; dumpsys tethering 2>/dev/null || true"
shell mount "mount | grep -Ei 'vendor|usb|storage|media' || true"
shell dmesg_focus "dmesg | grep -Ei 'drm|widevine|oemcrypto|cas|camera|media_codecs|media_profiles|dolby|dms|dvs|codec2|clstc|ipacm|ipa|tether|offload|audio|pal|agm|aw882|awinic|bt-sco|usb|typec|ucsi|thermal|perf|gnss|gps|location|libloc|qsap|linker|init' | tail -n 700 || true"
shell logcat_focus "logcat -d | grep -Ei 'Drm|Widevine|OEMCrypto|CAS|CameraProvider|MediaCodec|media_profiles|Dolby|DMS|DVS|Codec2|CLSTC|IPACM|IPA|Tether|Offload|AudioPolicy|PAL|Bluetooth|HFP|SCO|USB|UsbGadget|Thermal|thermal-engine|perf2|Perf|GNSS|Gps|Location|qsap|linker|init' | tail -n 1200 || true"

cat >"$out/README.txt" <<EOF
TB321FU M8.211/M8.223 vendor payload post-flash collection

serial=$serial
output=$out

This helper only collects evidence. It does not modify device state.
Human validation is still required for:
- camera video recording
- speaker second-channel/stereo
- Bluetooth HFP microphone
- USB host/accessory/audio
- Prime Video HD/download quality
- Dolby media C2 / DMS / DVS service health and protected media behavior
- CLSTC display tuning health and IPACM/tethering offload behavior
- sky-visible GNSS fix
- practical app performance/thermal behavior
EOF

printf '%s\n' "$out"
