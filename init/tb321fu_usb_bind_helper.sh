#!/system/bin/sh

log_marker() {
    echo "<0>TB321FU_BOOTMARK:$1" > /dev/kmsg
}

write_value_notrunc() {
    value="$1"
    path="$2"
    printf '%s' "$value" | dd of="$path" conv=notrunc status=none
}

controller="$(getprop sys.usb.controller)"
if [ -n "$controller" ]; then
    log_marker "USB_BIND_HELPER_CTRL_SYS"
else
    controller="$(getprop ro.boot.usbcontroller)"
    if [ -n "$controller" ]; then
        log_marker "USB_BIND_HELPER_CTRL_BOOT"
    else
        log_marker "USB_BIND_HELPER_NO_CTRL"
        exit 1
    fi
fi

log_marker "USB_BIND_HELPER_START"
log_marker "USB_BIND_HELPER_WRAPPER_V2"

log_marker "USB_BIND_HELPER_ASSUME_CONFIG_READY"
log_marker "USB_BIND_HELPER_ASSUME_CONFIGFS_READY"

dwc3_msm="$(getprop ro.boot.usb.dwc3_msm)"
if [ -z "$dwc3_msm" ]; then
    dwc3_msm="a600000.ssusb"
fi
mode_path="/sys/bus/platform/devices/$dwc3_msm/mode"

log_marker "USB_BIND_HELPER_EXEC_NATIVE_V2"
exec /vendor/bin/tb321fu_usb_bind_helper_native "$controller" "$mode_path"
