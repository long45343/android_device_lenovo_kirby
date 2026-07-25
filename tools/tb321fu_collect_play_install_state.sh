#!/bin/bash
set -euo pipefail

SERIAL="${1:-192.168.200.205:5555}"
OUT_DIR="${2:-}"

if [ -z "$OUT_DIR" ]; then
  OUT_DIR="/tmp/tb321fu_play_install_state_$(date +%Y%m%d_%H%M%S)"
fi

mkdir -p "$OUT_DIR"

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

run adb_state adb -s "$SERIAL" get-state

run android_state adb_shell '
printf "serial=%s\n" "$(getprop ro.serialno)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "verifiedbootstate=%s\n" "$(getprop ro.boot.verifiedbootstate)"
printf "uptime=%s\n" "$(cut -d" " -f1 /proc/uptime 2>/dev/null)"
printf "wlan0_ipv4=%s\n" "$(ip -4 addr show wlan0 2>/dev/null | sed -n "s/.*inet \([0-9.]*\).*/\1/p")"
id
getenforce
'

run package_paths adb_shell '
for p in com.android.vending com.google.android.gms com.google.android.gsf com.android.packageinstaller com.google.android.packageinstaller; do
  echo "== $p =="
  pm path "$p" 2>/dev/null || true
done
'

run package_state adb_shell '
for p in com.android.vending com.google.android.gms com.google.android.gsf com.android.packageinstaller com.google.android.packageinstaller; do
  echo "== $p =="
  dumpsys package "$p" 2>/dev/null | grep -E "versionName=|versionCode=|targetSdk=|pkgFlags=|privateFlags=|installerPackageName=|firstInstallTime=|lastUpdateTime=|User 0:|enabled=|hidden=|suspended=|stopped=|install permissions:|runtime permissions:|android.permission.INSTALL|android.permission.DELETE|android.permission.OBSERVE|android.permission.WRITE_SECURE_SETTINGS|android.permission.PACKAGE_USAGE_STATS|android.permission.REQUEST_INSTALL_PACKAGES|android.permission.UPDATE_PACKAGES_WITHOUT_USER_ACTION|android.permission.MANAGE_ROLLBACKS|android.permission.GRANT_RUNTIME_PERMISSIONS|android.permission.REVOKE_RUNTIME_PERMISSIONS" | head -220 || true
done
'

run appops adb_shell '
for p in com.android.vending com.google.android.gms com.google.android.gsf; do
  echo "== $p =="
  cmd appops get "$p" 2>/dev/null | grep -Ei "REQUEST_INSTALL_PACKAGES|RUN_IN_BACKGROUND|WAKE_LOCK|GET_USAGE_STATS|AUTO_REVOKE|PACKAGE|INSTALL|NETWORK|WIFI|LOCATION" || true
done
'

run locale_state adb_shell '
printf "persist.sys.locale=%s\n" "$(getprop persist.sys.locale)"
printf "persist.sys.locales=%s\n" "$(getprop persist.sys.locales)"
printf "ro.product.locale=%s\n" "$(getprop ro.product.locale)"
printf "settings.system_locales=%s\n" "$(settings get system system_locales 2>/dev/null)"
printf "\n== device locale cmd ==\n"
cmd locale get-device-locale 2>/dev/null || true
cmd locale list-device-locales 2>/dev/null || true
printf "\n== Play Store app locales ==\n"
cmd locale get-app-locales com.android.vending --user 0 2>&1 || true
cmd locale get-app-localeconfig com.android.vending --user 0 2>&1 || true
printf "\n== Play Store resource splits ==\n"
pm path com.android.vending 2>/dev/null | grep -Ei "split_config\\.(ja|en)|base\\.apk" || true
'

run packageinstaller_service adb_shell '
dumpsys packageinstaller 2>/dev/null || true
cmd package list staged-sessions 2>/dev/null || true
cmd package list staged-sessions --only-ready 2>/dev/null || true
cmd package list staged-sessions --only-sessionid 2>/dev/null || true
'

run play_services adb_shell '
service list | grep -Ei "package|installd|rollback|permission|usagestats|jobscheduler|deviceidle|netpolicy|connectivity" || true
cmd jobscheduler get-namespace-hashed-strings 2>/dev/null || true
'

run network_state adb_shell '
cmd connectivity report-networks 2>/dev/null || true
dumpsys connectivity 2>/dev/null | sed -n "1,220p"
dumpsys netpolicy 2>/dev/null | sed -n "1,220p"
'

run storage_state adb_shell '
df -h /data /cache /metadata 2>/dev/null || true
cmd diskstats 2>/dev/null || true
'

run recent_play_logcat adb -s "$SERIAL" logcat -d -v threadtime -b main,system,crash
grep -Ei 'Finsky|Phonesky|com\.android\.vending|PackageInstaller|PackageManager|PackageInstallerSession|install|INSTALL_FAILED|INSTALL_|DexOpt|dexopt|Gms|Google Play services|com\.google\.android\.gms|BackgroundInstallControl|PermissionManager|Rollback|staged session|DownloadManager|net::|java\.lang\.SecurityException|FATAL EXCEPTION|AndroidRuntime|ANR in' \
  "$OUT_DIR/recent_play_logcat.txt" >"$OUT_DIR/recent_play_install_focus.txt" || true

echo "$OUT_DIR"
