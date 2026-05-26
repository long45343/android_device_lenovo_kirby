#!/system/bin/sh

TRACE=/metadata/tb321fu_m3_2m_keymint_gate.log
SERVICE=android.hardware.security.keymint.IKeyMintDevice/default
PHASE="${1:-unknown}"

if [ "$(getprop ro.boot.tb321fu.strict_vdc_early_boot_ended)" != "1" ]; then
    exit 0
fi

mark() {
    msg="M32M_KEYMINT_GATE phase=$PHASE $*"
    echo "<0>TB321FU_BOOTMARK:$msg" > /dev/kmsg 2>/dev/null
    printf '%s\n' "$msg" >> "$TRACE" 2>/dev/null
}

snapshot_props() {
    printf 'qsee=%s keymint=%s keymint_spu=%s ks=%s sm=%s vndsm=%s' \
        "$(getprop init.svc.vendor.qseecomd)" \
        "$(getprop init.svc.vendor.keymint-qti)" \
        "$(getprop init.svc.vendor.keymint-spu-qti)" \
        "$(getprop init.svc.keystore2)" \
        "$(getprop init.svc.servicemanager)" \
        "$(getprop init.svc.vndservicemanager)"
}

one_line() {
    tr '\n' ' ' | cut -c1-220
}

mark "BEGIN $(snapshot_props)"

attempt=0
last_rc=0
last_out=none
while [ "$attempt" -lt 15 ]; do
    out="$(/system/bin/service check "$SERVICE" 2>&1)"
    last_rc=$?
    last_out="$(printf '%s' "$out" | one_line)"
    if printf '%s' "$out" | grep -q 'found'; then
        mark "FOUND attempt=$attempt rc=$last_rc out=$last_out $(snapshot_props)"
        sleep 1
        mark "SETTLE_DONE $(snapshot_props)"
        exit 0
    fi
    case "$attempt" in
        0|4|9|14)
            mark "POLL attempt=$attempt rc=$last_rc out=$last_out $(snapshot_props)"
            ;;
    esac
    sleep 1
    attempt=$((attempt + 1))
done

mark "TIMEOUT attempts=$attempt rc=$last_rc out=$last_out $(snapshot_props)"
exit 0
