#!/system/bin/sh
#
# One-shot boot guard for the TB321FU Wi-Fi start race.  The framework can keep
# SettingsStore WifiState=1 while the first boot-time STA start fails and leaves
# WifiController in DisabledState.  Do not run as a watchdog; retry only during
# the boot-complete window and only when the user setting still wants Wi-Fi on.

TAG=TB321FU_WIFI_BOOT_GUARD

log_msg() {
    /system/bin/log -t "$TAG" "$*"
    echo "<0>TB321FU_BOOTMARK:${TAG}:$*" > /dev/kmsg 2>/dev/null
}

wifi_on_setting() {
    settings get global wifi_on 2>/dev/null | tr -d '\r'
}

wifi_status() {
    cmd wifi status 2>/dev/null | tr -d '\r'
}

# Let boot-complete receivers and the Wi-Fi service settle before deciding that
# the boot-time ClientModeManager start has truly fallen back to DisabledState.
sleep 20

attempt=0
while [ "$attempt" -lt 4 ]; do
    attempt=$((attempt + 1))
    setting="$(wifi_on_setting)"
    status="$(wifi_status)"
    first_line="$(printf '%s\n' "$status" | sed -n '1p')"

    if [ "$setting" != "1" ]; then
        log_msg "skip attempt=$attempt wifi_on=$setting status=$first_line"
        exit 0
    fi

    if printf '%s\n' "$status" | grep -q '^Wifi is enabled'; then
        log_msg "ok attempt=$attempt status=$first_line"
        exit 0
    fi

    if printf '%s\n' "$status" | grep -q '^Wifi is disabled'; then
        log_msg "retry attempt=$attempt wifi_on=1 status=$first_line"
        svc wifi enable
        sleep 8
        status_after="$(wifi_status)"
        first_after="$(printf '%s\n' "$status_after" | sed -n '1p')"
        if printf '%s\n' "$status_after" | grep -q '^Wifi is enabled'; then
            log_msg "recovered attempt=$attempt status=$first_after"
            exit 0
        fi
        log_msg "retry_pending attempt=$attempt status=$first_after"
    else
        log_msg "observe attempt=$attempt wifi_on=1 status=$first_line"
    fi

    sleep 10
done

log_msg "give_up wifi_on=$(wifi_on_setting) status=$(printf '%s\n' "$(wifi_status)" | sed -n '1p')"
exit 0
