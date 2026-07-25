#!/bin/bash
set -euo pipefail

LAUNCH=0
ALLOW_PRIME_INTERRUPT=0
while [ "${1:-}" = "--launch" ] || [ "${1:-}" = "--allow-prime-interrupt" ]; do
  case "${1:-}" in
    --launch)
      LAUNCH=1
      shift
      ;;
    --allow-prime-interrupt)
      ALLOW_PRIME_INTERRUPT=1
      shift
      ;;
  esac
done

SERIAL="${1:-192.168.200.205:5555}"
OUT_DIR="${2:-}"

if [ -z "$OUT_DIR" ]; then
  OUT_DIR="/tmp/tb321fu_drminfo_ads_dynamite_$(date +%Y%m%d_%H%M%S)"
fi

mkdir -p "$OUT_DIR/apks"

run() {
  local name="$1"
  shift
  {
    echo "# $name"
    echo "# $(date -Is)"
    "$@"
  } >"$OUT_DIR/$name.txt" 2>&1 || true
}

adb_shell() {
  adb -s "$SERIAL" shell "$@" | tr -d '\r'
}

pull_device_file() {
  local src="$1"
  local dst="$2"
  if adb -s "$SERIAL" pull "$src" "$dst" >"$dst.pull.log" 2>&1; then
    return 0
  fi
  adb -s "$SERIAL" exec-out su 0 cat "$src" >"$dst" 2>"$dst.su_cat.log" || return 1
}

run adb_state adb -s "$SERIAL" get-state

run android_state adb_shell '
printf "serial=%s\n" "$(getprop ro.serialno)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "verifiedbootstate=%s\n" "$(getprop ro.boot.verifiedbootstate)"
printf "uptime=%s\n" "$(cut -d" " -f1 /proc/uptime 2>/dev/null)"
id
getenforce
'

run packages adb_shell '
for p in com.androidfung.drminfo com.google.android.gms com.android.webview com.google.android.webview com.android.vending; do
  echo "== $p =="
  pm path "$p" 2>/dev/null || true
  dumpsys package "$p" 2>/dev/null | grep -E "versionName=|versionCode=|targetSdk=|pkgFlags=|privateFlags=|installerPackageName=|firstInstallTime=|lastUpdateTime=" | head -120 || true
done
'

run webview adb_shell 'dumpsys webviewupdate'

run drm_services adb_shell '
service list | grep -Ei "drm|cas|media" || true
lshal 2>/dev/null | grep -Ei "drm|cas|widevine|hdcp" || true
getprop | grep -Ei "drm|widevine|oemcrypto|media\\.c2|stagefright" | sort || true
'

run chimera_inventory adb_shell '
find /data/user_de/0/com.google.android.gms/app_chimera -maxdepth 5 -type f \( -iname "*Ads*Dynamite*.apk" -o -iname "*ads*dynamite*.apk" -o -iname "*Dynamite*.apk" \) -printf "%p %s\n" 2>/dev/null | sort
'

GMS_PATHS="$OUT_DIR/gms_pm_paths.txt"
adb_shell 'pm path com.google.android.gms' >"$GMS_PATHS" 2>/dev/null || true

while IFS= read -r line; do
  case "$line" in
    package:*split_AdsDynamite_installtime.apk)
      src="${line#package:}"
      pull_device_file "$src" "$OUT_DIR/apks/split_AdsDynamite_installtime.apk" || true
      ;;
  esac
done <"$GMS_PATHS"

ADS_LIST="$OUT_DIR/ads_remote_paths.txt"
adb_shell 'find /data/user_de/0/com.google.android.gms/app_chimera -maxdepth 5 -type f -iname "*AdsFdrDynamite*.apk" -printf "%p\n" 2>/dev/null | grep -E "/app_chimera/m/[0-9a-f]+/[^/]*AdsFdrDynamite[^/]*\\.apk$" | sort' >"$ADS_LIST" || true

idx=0
while IFS= read -r src; do
  [ -n "$src" ] || continue
  idx=$((idx + 1))
  base="$(basename "$src")"
  pull_device_file "$src" "$OUT_DIR/apks/remote_${idx}_${base}" || true
done <"$ADS_LIST"

python3 - "$OUT_DIR/apks" >"$OUT_DIR/dex_classdef_report.txt" 2>&1 <<'PY'
import pathlib
import struct
import sys
import zipfile

apk_dir = pathlib.Path(sys.argv[1])
target = "Lcom/google/android/gms/chimera/DynamiteModuleInitializer;"
near = "Lcom/google/android/gms/chimera/"

def u4(buf, off):
    return struct.unpack_from("<I", buf, off)[0]

def uleb(buf, off):
    result = 0
    shift = 0
    pos = off
    while True:
        b = buf[pos]
        pos += 1
        result |= (b & 0x7f) << shift
        if not (b & 0x80):
            return result, pos
        shift += 7

def dex_string(buf, off):
    _, pos = uleb(buf, off)
    end = buf.index(0, pos)
    return buf[pos:end].decode("utf-8", "replace")

def inspect_dex(data):
    if data[:3] != b"dex":
        return {"error": "not dex"}
    string_size, string_off = u4(data, 56), u4(data, 60)
    type_size, type_off = u4(data, 64), u4(data, 68)
    class_size, class_off = u4(data, 96), u4(data, 100)
    strings = [dex_string(data, u4(data, string_off + i * 4)) for i in range(string_size)]
    type_desc = [strings[u4(data, type_off + i * 4)] for i in range(type_size)]
    class_defs = {}
    for i in range(class_size):
        off = class_off + i * 32
        class_idx = u4(data, off)
        class_data_off = u4(data, off + 24)
        class_defs[type_desc[class_idx]] = class_data_off
    chimera_defs = [s for s in class_defs if s.startswith(near)]
    return {
        "strings": string_size,
        "types": type_size,
        "classes": class_size,
        "target_type": target in type_desc,
        "target_def": target in class_defs,
        "target_class_data_off": class_defs.get(target),
        "chimera_def_count": len(chimera_defs),
        "chimera_defs_sample": chimera_defs[:20],
    }

for apk in sorted(apk_dir.glob("*.apk")):
    print(f"== {apk.name} ==")
    try:
        with zipfile.ZipFile(apk) as zf:
            dex_names = [n for n in zf.namelist() if n.startswith("classes") and n.endswith(".dex")]
            for dex_name in dex_names:
                print(f"-- {dex_name} --")
                info = inspect_dex(zf.read(dex_name))
                for key, value in info.items():
                    if isinstance(value, list):
                        print(f"{key}=")
                        for item in value:
                            print(f"  {item}")
                    else:
                        print(f"{key}={value}")
    except Exception as exc:
        print(f"error={exc!r}")
PY

if [ "$LAUNCH" = 1 ]; then
  run drminfo_launch_preflight adb_shell '
date -Is
printf "service.adb.root=%s\n" "$(getprop service.adb.root)"
printf "sys.boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "window_focus=\n"
dumpsys window | grep -E "mCurrentFocus|mFocusedApp|mTopFullscreenOpaqueWindowState" | head -n 30 || true
printf "activity_focus=\n"
dumpsys activity activities | grep -E "topResumedActivity|ResumedActivity|mResumedActivity" | head -n 30 || true
'
  if [ "$ALLOW_PRIME_INTERRUPT" != 1 ] &&
     grep -q 'com.amazon.avod.thirdpartyclient/com.amazon.avod.app.PlayerActivity' \
       "$OUT_DIR/drminfo_launch_preflight.txt" 2>/dev/null; then
    {
      printf 'drminfo_launch_refused=1\n'
      printf 'reason=prime_player_activity_foreground\n'
      printf 'allow_override=--allow-prime-interrupt\n'
      printf 'risk=launching_drm_info_interrupts_protected_prime_playback_and_can_reproduce_static_reboot_boundary\n'
    } >"$OUT_DIR/drminfo_launch_refused.txt"
    echo "$OUT_DIR"
    exit 20
  fi
  run drminfo_launch_start adb_shell 'date -Is; logcat -c; am force-stop com.androidfung.drminfo; am start -W -n com.androidfung.drminfo/.MobileActivity'
  sleep 8
  run drminfo_launch_logcat adb -s "$SERIAL" logcat -d -v threadtime -b main,system,crash
  grep -E 'AndroidRuntime|FATAL EXCEPTION|com\.androidfung\.drminfo|Dynamite|Chimera|Ads|ads|WebView|webview|Gms|GMS|Widevine|WVCdm|OEMCrypto|Drm|drm' \
    "$OUT_DIR/drminfo_launch_logcat.txt" >"$OUT_DIR/drminfo_launch_focus.txt" || true
fi

remote_ads_count="$(grep -c '^/' "$ADS_LIST" 2>/dev/null || true)"
remote_target_classes2="$(awk '
  /^== remote_/ { apk = $0; next }
  /^== / { apk = ""; next }
  /^-- classes2\.dex --/ { dex = $0 }
  /^-- classes/ && $0 !~ /^-- classes2\.dex --/ { dex = $0 }
  apk ~ /^== remote_/ && dex == "-- classes2.dex --" && /^target_def=True$/ { found = 1 }
  END { print found + 0 }
' "$OUT_DIR/dex_classdef_report.txt" 2>/dev/null || true)"
remote_target_classesdex="$(awk '
  /^== remote_/ { apk = $0; next }
  /^== / { apk = ""; next }
  /^-- classes\.dex --/ { dex = $0 }
  /^-- classes/ && $0 !~ /^-- classes\.dex --/ { dex = $0 }
  apk ~ /^== remote_/ && dex == "-- classes.dex --" && /^target_def=True$/ { found = 1 }
  END { print found + 0 }
' "$OUT_DIR/dex_classdef_report.txt" 2>/dev/null || true)"
installtime_target_classesdex="$(awk '
  /^== split_AdsDynamite_installtime\.apk ==/ { apk = $0 }
  /^== / && $0 !~ /^== split_AdsDynamite_installtime\.apk ==/ { apk = $0 }
  /^-- classes\.dex --/ { dex = $0 }
  /^-- classes/ && $0 !~ /^-- classes\.dex --/ { dex = $0 }
  apk == "== split_AdsDynamite_installtime.apk ==" && dex == "-- classes.dex --" && /^target_def=True$/ { found = 1 }
  END { print found + 0 }
' "$OUT_DIR/dex_classdef_report.txt" 2>/dev/null || true)"
launch_refused=0
if [ -s "$OUT_DIR/drminfo_launch_refused.txt" ]; then
  launch_refused=1
fi
launch_fatal_count=0
launch_unknown_path_count=0
launch_dynamite_loader_failure_count=0
launch_dynamite_package_count=0
launch_displayed_count=0
if [ -s "$OUT_DIR/drminfo_launch_focus.txt" ]; then
  launch_fatal_count="$(grep -Eic 'FATAL EXCEPTION|AndroidRuntime|Force finishing .*com\.androidfung\.drminfo|Process .*com\.androidfung\.drminfo.*has died' "$OUT_DIR/drminfo_launch_focus.txt" 2>/dev/null || true)"
  launch_unknown_path_count="$(grep -Ec 'ClassLoader referenced unknown path: .*/com\.google\.android\.gms/.*AdsFdrDynamite|Failed to validate PathClassLoader|ClassNotFoundException|NoClassDefFoundError|LoadingException|Unable to instantiate|RuntimeException' "$OUT_DIR/drminfo_launch_focus.txt" 2>/dev/null || true)"
  launch_dynamite_loader_failure_count="$(grep -Ec 'DynamiteLoaderV2Impl: Failed to create module context|Failed to load module descriptor|Failed to instantiate dynamite module' "$OUT_DIR/drminfo_launch_focus.txt" 2>/dev/null || true)"
  launch_dynamite_package_count="$(grep -Ec 'DynamitePackage: Instantiated singleton DynamitePackage|DynamitePackage: Instantiating com\.google\.android\.gms\.ads\.Chimera' "$OUT_DIR/drminfo_launch_focus.txt" 2>/dev/null || true)"
  launch_displayed_count="$(grep -Ec 'Displayed com\.androidfung\.drminfo/\.MobileActivity' "$OUT_DIR/drminfo_launch_focus.txt" 2>/dev/null || true)"
fi

classification="drminfo_ads_state_collected"
next_action="inspect summary and decide whether launch, module refresh, or Chimera loader compatibility is next"
if [ "$launch_refused" = "1" ]; then
  classification="drminfo_launch_refused_prime_foreground"
  next_action="do not launch DRM Info while Prime PlayerActivity is foreground unless intentionally reproducing the interruption boundary"
elif [ "${remote_ads_count}" = "0" ]; then
  classification="drminfo_ads_remote_module_missing"
  next_action="refresh or repopulate the GMS AdsFdrDynamite Chimera module before retesting DRM Info"
elif [ "${remote_target_classes2}" = "1" ] && [ "${installtime_target_classesdex}" = "1" ]; then
  classification="drminfo_ads_remote_multidex_boundary"
  next_action="continue at GMS AdsFdrDynamite multiDEX/Chimera loader compatibility or remote module refresh"
elif [ "${remote_target_classesdex}" = "1" ]; then
  classification="drminfo_ads_remote_classesdex_boundary_not_present"
  next_action="if DRM Info still fails, inspect launch crash because the known remote classes2 boundary is not present"
fi

if [ "$LAUNCH" = "1" ] && [ "$launch_refused" != "1" ]; then
  if [ "${launch_fatal_count}" = "0" ] &&
     [ "${launch_unknown_path_count}" = "0" ] &&
     [ "${launch_dynamite_loader_failure_count}" = "0" ] &&
     [ "${launch_displayed_count}" != "0" ] &&
     [ "${launch_dynamite_package_count}" != "0" ]; then
    classification="drminfo_ads_dynamite_launch_positive"
    next_action="DRM Info launch/AdsDynamite hardening is first-pass positive; keep longer app soak/manual UI confirmation as hardening"
  elif [ "${launch_fatal_count}" = "0" ]; then
    classification="${classification}_launch_no_fatal_seen"
    next_action="check foreground/UI result; if DRM Info still visually fails, collect window/dropbox evidence"
  else
    classification="${classification}_launch_failure_seen"
    next_action="inspect drminfo_launch_focus.txt and decide between AdsFdrDynamite cache refresh and loader compatibility"
  fi
fi

{
  printf 'artifact_dir=%s\n' "$OUT_DIR"
  printf 'serial=%s\n' "$SERIAL"
  printf 'launch_requested=%s\n' "$LAUNCH"
  printf 'launch_refused=%s\n' "$launch_refused"
  printf 'remote_ads_count=%s\n' "$remote_ads_count"
  printf 'remote_target_classesdex=%s\n' "$remote_target_classesdex"
  printf 'remote_target_classes2=%s\n' "$remote_target_classes2"
  printf 'installtime_target_classesdex=%s\n' "$installtime_target_classesdex"
  printf 'launch_fatal_count=%s\n' "$launch_fatal_count"
  printf 'launch_unknown_path_count=%s\n' "$launch_unknown_path_count"
  printf 'launch_dynamite_loader_failure_count=%s\n' "$launch_dynamite_loader_failure_count"
  printf 'launch_dynamite_package_count=%s\n' "$launch_dynamite_package_count"
  printf 'launch_displayed_count=%s\n' "$launch_displayed_count"
  printf 'classification=%s\n' "$classification"
  printf 'next_action=%s\n' "$next_action"
  printf '\n## ads remote paths\n'
  cat "$ADS_LIST" 2>/dev/null || true
  printf '\n## dex target summary\n'
  awk '/^== /{apk=$0} /^-- classes/{dex=$0} /^target_type=|^target_def=|^target_class_data_off=/{print apk " " dex " " $0}' "$OUT_DIR/dex_classdef_report.txt" 2>/dev/null || true
  if [ -s "$OUT_DIR/drminfo_launch_refused.txt" ]; then
    printf '\n## launch refused\n'
    cat "$OUT_DIR/drminfo_launch_refused.txt"
  fi
  if [ -s "$OUT_DIR/drminfo_launch_focus.txt" ]; then
    printf '\n## launch focus tail\n'
    tail -n 220 "$OUT_DIR/drminfo_launch_focus.txt"
  fi
} >"$OUT_DIR/summary.txt"

echo "$OUT_DIR"
