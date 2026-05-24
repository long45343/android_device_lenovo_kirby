#!/system/bin/sh

RAWDUMP=/dev/block/by-name/rawdump
if [ ! -e "$RAWDUMP" ]; then
    RAWDUMP=/dev/block/sda14
fi

idx=0
write_marker() {
    msg="TB321FU_RAWDUMP_PROBE:TB321FU_STALLWATCH[$idx]:$*"
    echo "<0>TB321FU_BOOTMARK:TB321FU_STALLWATCH[$idx]:$*" > /dev/kmsg 2>/dev/null
    if [ -w "$RAWDUMP" ]; then
        offset=$((0xb7000 + idx * 512))
        printf '%s\n' "$msg" | dd of="$RAWDUMP" bs=1 seek="$offset" conv=notrunc 2>/dev/null
    fi
    idx=$((idx + 1))
}

wchan_for() {
    pid="$1"
    if [ -n "$pid" ] && [ -r "/proc/$pid/wchan" ]; then
        cat "/proc/$pid/wchan" 2>/dev/null
    else
        echo none
    fi
}

if [ "$1" = "binder_probe" ]; then
    idx=120
    svc_out="$(/system/bin/service check android.system.keystore2.IKeystoreService/default 2>&1)"
    svc_rc=$?
    svc_out="$(printf '%s' "$svc_out" | tr '\n' ' ' | cut -c1-260)"
    ks_pid="$(pidof keystore2 2>/dev/null | tr ' ' ',')"
    ks_wchan="$(wchan_for "${ks_pid%%,*}")"
    audit_count="$(dmesg 2>/dev/null | grep -ciE 'avc|denied|keystore2|linker')"
    audit_tail="$(dmesg 2>/dev/null | grep -iE 'avc|denied|keystore2|linker' | tail -n 1 | tr '\n' ' ' | cut -c1-240)"
    [ -n "$audit_count" ] || audit_count=unavailable
    [ -n "$audit_tail" ] || audit_tail=none
    write_marker "binder_probe rc=$svc_rc out=$svc_out ks=$ks_pid:$ks_wchan kssvc=$(getprop init.svc.keystore2) audit_count=$audit_count"
    write_marker "binder_probe_audit_tail=$audit_tail"
    exit 0
fi

write_marker "start"
for sample in 0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29; do
    vold_pid="$(pidof vold 2>/dev/null | tr ' ' ',')"
    ks_pid="$(pidof keystore2 2>/dev/null | tr ' ' ',')"
    km_pid="$(pidof android.hardware.security.keymint-service-qti 2>/dev/null | tr ' ' ',')"
    qsee_pid="$(pidof qseecomd 2>/dev/null | tr ' ' ',')"
    data_mount="$(awk '$2 == "/data" { print $3 ":" $1 }' /proc/mounts 2>/dev/null | head -n 1)"
    [ -n "$data_mount" ] || data_mount=none
    write_marker "sample=$sample data=$data_mount vold=$vold_pid:$(wchan_for "${vold_pid%%,*}") ks=$ks_pid:$(wchan_for "${ks_pid%%,*}") km=$km_pid:$(wchan_for "${km_pid%%,*}") qsee=$qsee_pid:$(wchan_for "${qsee_pid%%,*}") vsvc=$(getprop init.svc.vold) kssvc=$(getprop init.svc.keystore2) kmsvc=$(getprop init.svc.vendor.keymint-qti) qseesvc=$(getprop init.svc.vendor.qseecomd) stage=$(getprop sys.tb321fu.stage.deferred_late_mount)"
    sleep 3
done
write_marker "done"
