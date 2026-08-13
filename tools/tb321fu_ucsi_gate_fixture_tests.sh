#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
reboot_gate="$script_dir/tb321fu_perf_ucsi_reboot_gate.sh"
interaction_gate="$script_dir/tb321fu_ucsi_interaction_gate.sh"
fixture_root="$(mktemp -d)"
fake_bin="$fixture_root/bin"
state_dir="$fixture_root/state"
mkdir -p "$fake_bin" "$state_dir"
trap 'rm -rf "$fixture_root"' EXIT

cat > "$fake_bin/sleep" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF

cat > "$fake_bin/adb" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
state_dir="${FAKE_ADB_STATE_DIR:?}"
fault="${FAKE_ADB_FAULT:-none}"
if [[ -n "${FAKE_ADB_CONTACT_MARKER:-}" ]]; then
  printf 'contacted\n' > "$FAKE_ADB_CONTACT_MARKER"
fi
serial=HA2C5K1V
fingerprint='Lenovo/TB321FU_PRC/TB321FU:14/fixture:user/release-keys'
ucsi_base='/sys/devices/platform/soc/soc:qcom,pmic_glink/soc:qcom,pmic_glink:qcom,ucsi/power_supply/ucsi-source-psy-soc:qcom,pmic_glink:qcom,ucsi2'
mkdir -p "$state_dir"
[[ -f "$state_dir/boot" ]] || printf '0\n' > "$state_dir/boot"
[[ -f "$state_dir/offline" ]] || printf '0\n' > "$state_dir/offline"
[[ -f "$state_dir/snapshot" ]] || printf '0\n' > "$state_dir/snapshot"

if [[ "${1:-}" == -s ]]; then
  [[ "${2:-}" == "$serial" ]] || exit 1
  shift 2
fi
command="${1:-}"
shift || true

boot_id() {
  local boot
  boot="$(<"$state_dir/boot")"
  printf '00000000-0000-0000-0000-%012d\n' "$boot"
}

emit_wakeup() {
  local path="$1" inode="$2" context="$3"
  local child child_context child_inode child_value
  printf 'ucsi_wakeup_entry=%s\n' "$path"
  printf 'ucsi_path=%s\n' "$path"
  printf 'ucsi_dir_context=%s\n' "$context"
  printf 'ucsi_dir_inode=%s\n' "$inode"
  if [[ "$fault" == wrong_dir_mode ]]; then
    printf 'ucsi_dir_mode=700\n'
  else
    printf 'ucsi_dir_mode=755\n'
  fi
  child_inode=$((inode + 1))
  for child in name active_count event_count active_time_ms total_time_ms max_time_ms last_change_ms; do
    child_context=unknown
    child_value=unknown
    if [[ "$fault" == pre_fix_signature ]]; then
      child_context='u:object_r:sysfs:s0'
      if [[ "$child" == name ]]; then
        child_value=fake_ucsi
      else
        child_value=$child_inode
      fi
    elif [[ "$fault" == readable_child && "$child" == active_count ]]; then
      child_context='u:object_r:sysfs_wakeup:s0'
      child_value=7
    elif [[ "$fault" == wrong_child_context && "$child" == active_count ]]; then
      child_context='u:object_r:sysfs:s0'
    fi
    if [[ "$child_context" == unknown ]]; then
      printf 'ucsi_child_%s_inode=unknown\n' "$child"
    else
      printf 'ucsi_child_%s_inode=%s\n' "$child" "$child_inode"
    fi
    printf 'ucsi_child_%s_context=%s\n' "$child" "$child_context"
    printf 'ucsi_stat_%s=%s\n' "$child" "$child_value"
    child_inode=$((child_inode + 1))
  done
}

emit_ucsi() {
  local boot context path
  boot="$(<"$state_dir/boot")"
  context='u:object_r:sysfs_wakeup:s0'
  [[ "$fault" == pre_fix_signature ]] && context='u:object_r:sysfs:s0'
  [[ "$fault" == unknown_dir ]] && context=unknown
  path="$ucsi_base/wakeup46"
  printf 'ucsi_root_context=u:object_r:sysfs:s0\n'
  if [[ "$fault" == sibling_overcapture ]]; then
    printf 'ucsi_negative_uevent_context=u:object_r:sysfs_wakeup:s0\n'
  else
    printf 'ucsi_negative_uevent_context=unknown\n'
  fi
  if [[ "$fault" == uevent_missing ]]; then
    printf 'ucsi_negative_uevent_present=0\n'
  else
    printf 'ucsi_negative_uevent_present=1\n'
  fi
  printf 'ucsi_root=%s\n' "$ucsi_base"
  if [[ "$fault" == missing_index && "$boot" == 5 ]]; then
    printf 'ucsi_wakeup_entry=%s\n' "$path"
  else
    emit_wakeup "$path" 1000 "$context"
  fi
  if [[ "$fault" == two_entries ]]; then
    emit_wakeup "$ucsi_base/wakeup47" 2000 "$context"
  elif [[ "$fault" == wakeup_count ]]; then
    printf 'ucsi_wakeup_entry=%s/wakeup_count\n' "$ucsi_base"
  fi
  if [[ "$fault" == sibling_overcapture ]]; then
    printf 'ucsi_sibling_type_context=u:object_r:sysfs_wakeup:s0\n'
  else
    printf 'ucsi_sibling_type_context=u:object_r:sysfs_batteryinfo:s0\n'
  fi
  printf 'ucsi_sibling_type_value=USB\n'
  printf 'ucsi_sibling_online_context=u:object_r:sysfs_batteryinfo:s0\n'
  printf 'ucsi_sibling_online_value=1\n'
}

emit_snapshot() {
  local snapshot boot sleep_time wake_time power_reason
  snapshot="$(<"$state_dir/snapshot")"
  snapshot=$((snapshot + 1))
  printf '%s\n' "$snapshot" > "$state_dir/snapshot"
  boot="$(<"$state_dir/boot")"
  if [[ "$fault" == boot_mismatch && "$snapshot" -ge 2 ]]; then
    boot=$((boot + 1))
  fi
  printf 'timestamp=2026-08-12T00:00:00+09:00\n'
  printf 'boot_id=00000000-0000-0000-0000-%012d\n' "$boot"
  printf 'serialno=%s\nboot_completed=1\nslot=_a\n' "$serial"
  printf 'vendor_build_fingerprint=%s\nadb_uid=2000\nselinux=Enforcing\n' "$fingerprint"
  if [[ "$fault" == system_suspend_missing ]]; then
    printf 'system_suspend_pid=unknown\nsystem_suspend_binder_found=0\n'
  else
    printf 'system_suspend_pid=4321\nsystem_suspend_binder_found=1\n'
  fi
  printf 'uptime=100.00 700.00\nsuspend_success=unknown\n'
  sleep_time=10
  wake_time=20
  if (( snapshot >= 2 )) && [[ "$fault" != no_suspend_transition ]]; then
    sleep_time=30
    wake_time=40
  fi
  if [[ "$fault" == folio_wake_unchanged && "$snapshot" -ge 2 ]]; then
    wake_time=20
  fi
  if [[ "$fault" == power_format_drift && "$snapshot" -ge 2 ]]; then
    sleep_time=30ms
  fi
  power_reason="${FAKE_ADB_POWER_REASON:-power_button}"
  if [[ "$fault" == wrong_lid_reason ]]; then
    power_reason=timeout
  fi
  if [[ "$fault" == folio_asleep_after && "$snapshot" -ge 2 ]]; then
    printf 'power_wakefulness=Asleep\n'
  else
    printf 'power_wakefulness=Awake\n'
  fi
  printf 'power_last_sleep_time_ms=%s\n' "$sleep_time"
  printf 'power_last_wake_time_ms=%s\n' "$wake_time"
  printf 'power_last_sleep_reason=%s\n' "$power_reason"
  printf 'kernel_post_boot=stopped\nmem_sleep=[s2idle] deep\n'
  printf 'policy0_governor=walt\npolicy0_min=556800\n'
  printf 'policy2_governor=walt\npolicy2_min=614400\n'
  printf 'policy5_governor=walt\npolicy5_min=499200\n'
  printf 'policy7_governor=walt\npolicy7_min=672000\n'
  emit_ucsi
}

emit_checkin() {
  local snapshot boot time count
  [[ "$fault" == kwl_missing ]] && return 0
  snapshot="$(<"$state_dir/snapshot")"
  boot="$(<"$state_dir/boot")"
  if (( snapshot > 0 )); then
    time=$((snapshot * 100))
    count=$snapshot
    if [[ "$fault" == kwl_decrease ]]; then
      time=$(((3 - snapshot) * 100))
      count=$((3 - snapshot))
    elif [[ "$fault" == kwl_frozen ]]; then
      time=100
      count=1
    fi
  else
    time=$((boot * 10))
    count=$boot
  fi
  if [[ "$fault" == kwl_name_mismatch ]]; then
    printf '9,0,l,kwl,"wrong-ucsi-source",%s,%s,-1,-1\n' "$time" "$count"
  else
    printf '9,0,l,kwl,"ucsi-source-psy-soc:qcom,pmic_glink:qcom,ucsi2",%s,%s,-1,-1\n' "$time" "$count"
  fi
  if [[ "$fault" == kwl_duplicate ]]; then
    printf '9,0,l,kwl,"ucsi-source-psy-soc:qcom,pmic_glink:qcom,ucsi2",%s,%s,-1,-1\n' "$time" "$count"
  fi
}

case "$command" in
  get-state)
    offline="$(<"$state_dir/offline")"
    if (( offline > 0 )); then
      printf '%s\n' $((offline - 1)) > "$state_dir/offline"
      printf 'offline\n'
    else
      printf 'device\n'
    fi
    ;;
  get-serialno) printf '%s\n' "$serial" ;;
  reboot)
    boot="$(<"$state_dir/boot")"
    boot=$((boot + 1))
    printf '%s\n' "$boot" > "$state_dir/boot"
    printf '1\n' > "$state_dir/offline"
    if [[ "$fault" == mutate_hash && "$boot" == 5 ]]; then
      printf 'mutated\n' >> "${FAKE_MUTATE_IMAGE:?}"
    elif [[ "$fault" == mutate_policy && "$boot" == 5 ]]; then
      printf '; mutated\n' >> "${FAKE_MUTATE_POLICY:?}"
    fi
    ;;
  shell)
    joined="$*"
    case "$joined" in
      'getprop sys.boot_completed') printf '1\n' ;;
      'getprop ro.serialno') printf '%s\n' "$serial" ;;
      'getprop ro.boot.slot_suffix') printf '_a\n' ;;
      'getprop ro.vendor.build.fingerprint') printf '%s\n' "$fingerprint" ;;
      'getprop ro.build.fingerprint') printf 'lineage/fixture\n' ;;
      'getprop ro.build.type') printf 'user\n' ;;
      'getprop ro.debuggable') printf '0\n' ;;
      'getprop ro.boot.verifiedbootstate') printf 'green\n' ;;
      'getprop init.svc.perf2-hal-1-0') printf 'running\n' ;;
      'cat /proc/sys/kernel/random/boot_id') boot_id ;;
      'cat /proc/uptime') printf '100.00 700.00\n' ;;
      'cat /sys/power/mem_sleep') printf '[s2idle] deep\n' ;;
      'id -u') printf '2000\n' ;;
      'getenforce') printf 'Enforcing\n' ;;
      'pidof vendor.qti.hardware.perf2-hal-service') printf '1234\n' ;;
      'pidof android.system.suspend-service')
        [[ "$fault" == system_suspend_missing ]] || printf '4321\n'
        ;;
      'service check vendor.qti.hardware.perf2.IPerf/default')
        printf 'Service vendor.qti.hardware.perf2.IPerf/default: found\n'
        ;;
      'service check android.system.suspend.ISystemSuspend/default')
        if [[ "$fault" == system_suspend_missing ]]; then
          printf 'Service android.system.suspend.ISystemSuspend/default: not found\n'
        else
          printf 'Service android.system.suspend.ISystemSuspend/default: found\n'
        fi
        ;;
      'logcat -b crash -d'|'logcat -b crash -v epoch -d')
        printf '%s\n' '--------- beginning of crash'
        ;;
      'dumpsys batterystats --history')
        snapshot="$(<"$state_dir/snapshot")"
        printf '  08-12 00:00:00.000 095 +running\n'
        printf '  08-12 00:00:01.000 095 -running\n'
        if (( snapshot >= 2 )) && [[ "$fault" != no_suspend_transition ]]; then
          printf '  08-12 00:00:02.000 095 +running\n'
          printf '  08-12 00:00:03.000 095 -running\n'
        fi
        ;;
      'dumpsys batterystats --checkin') emit_checkin ;;
      *"printf 'timestamp='"*) emit_snapshot ;;
      *"printf 'ucsi_root_context='"*) emit_ucsi ;;
      *'printf "kernel_post_boot="'*)
        printf 'kernel_post_boot=stopped\nmem_sleep=[s2idle] deep\n'
        printf 'policy0_governor=walt\npolicy0_min=556800\n'
        printf 'policy2_governor=walt\npolicy2_min=614400\n'
        printf 'policy5_governor=walt\npolicy5_min=499200\n'
        printf 'policy7_governor=walt\npolicy7_min=672000\n'
        ;;
      *'logcat -b all -v epoch -d'*)
        epoch="$(date +%s)"
        if [[ "$fault" == focused_avc ]]; then
          printf '%s.100 1 1 W audit: avc: denied { read } name="active_count" dev="sysfs" ino=1002 scontext=u:r:system_suspend:s0 tcontext=u:object_r:sysfs:s0 tclass=file\n' "$epoch"
        else
          [[ "$fault" == usb_outside_window ]] && epoch=$((epoch - 100))
          remove_epoch="${epoch}.110"
          add_epoch="${epoch}.210"
          if [[ "$fault" == usb_reversed_order ]]; then
            remove_epoch="${epoch}.210"
            add_epoch="${epoch}.110"
          fi
          printf '%s 1 1 I adbd    : UsbFfs: connection terminated: fixture\n' "${epoch}.100"
          if [[ "$fault" != usb_missing_remove ]]; then
            printf '%s 1 1 I android.hardware.usb-service.qti: uevent received remove@/devices/platform/soc/soc:qcom,pmic_glink/soc:qcom,pmic_glink:qcom,ucsi/typec/port0/port0-partner\n' "$remove_epoch"
            if [[ "$fault" == usb_two_removes_no_add ]]; then
              printf '%s 1 1 I android.hardware.usb-service.qti: uevent received remove@/devices/platform/soc/soc:qcom,pmic_glink/soc:qcom,pmic_glink:qcom,ucsi/typec/port0/port0-partner\n' "${epoch}.120"
            fi
          fi
          if [[ "$fault" != usb_missing_connected_transition ]]; then
            printf '%s 1 1 I android.hardware.usb-service.qti: 2:port0 connected:0 canChangeMode:1\n' "$remove_epoch"
          fi
          if [[ "$fault" != usb_missing_add && "$fault" != usb_two_removes_no_add ]]; then
            printf '%s 1 1 I android.hardware.usb-service.qti: uevent received add@/devices/platform/soc/soc:qcom,pmic_glink/soc:qcom,pmic_glink:qcom,ucsi/typec/port0/port0-partner\n' "$add_epoch"
          fi
          if [[ "$fault" != usb_missing_connected_transition ]]; then
            printf '%s 1 1 I android.hardware.usb-service.qti: 2:port0 connected:1 canChangeMode:1\n' "$add_epoch"
          fi
          printf '%s 1 1 I UsbPortManager: USB port changed: port=UsbPort{id=port0, status=UsbPortStatus{connected=true, currentMode=ufp, currentPowerRole=sink, currentDataRole=device}}\n' "${epoch}.220"
        fi
        ;;
      *'logcat -b all -d'*)
        if [[ "$fault" == focused_avc ]]; then
          printf 'audit: avc: denied { read } name="active_count" dev="sysfs" ino=1002 scontext=u:r:system_suspend:s0 tcontext=u:object_r:sysfs:s0 tclass=file\n'
        fi
        ;;
      *) ;;
    esac
    ;;
  *) exit 1 ;;
esac
EOF

chmod +x "$fake_bin/adb" "$fake_bin/sleep"
export PATH="$fake_bin:$PATH"
export FAKE_ADB_STATE_DIR="$state_dir"

reset_fixture() {
  local vendor_sha odm_sha vbmeta_sha
  rm -rf "$state_dir"
  mkdir -p "$state_dir"
  printf 'vendor\n' > "$fixture_root/vendor.img"
  printf 'odm\n' > "$fixture_root/odm.img"
  printf 'vbmeta\n' > "$fixture_root/vbmeta.img"
  vendor_sha="$(sha256sum "$fixture_root/vendor.img" | awk '{print $1}')"
  odm_sha="$(sha256sum "$fixture_root/odm.img" | awk '{print $1}')"
  vbmeta_sha="$(sha256sum "$fixture_root/vbmeta.img" | awk '{print $1}')"
  cat > "$fixture_root/carrier_manifest.env" <<EOF
classification=fixture_immutable_carrier
serial=HA2C5K1V
target_slot=a
write_count=3
write_1_partition=vendor_a
write_1_image=vendor.img
write_1_sha256=$vendor_sha
write_2_partition=odm_a
write_2_image=odm.img
write_2_sha256=$odm_sha
write_3_partition=vbmeta_a
write_3_image=vbmeta.img
write_3_sha256=$vbmeta_sha
write_order=vendor_a,odm_a,vbmeta_a
vbmeta_written_last=yes
EOF
  cat > "$fixture_root/ucsi_policy.cil" <<'EOF'
(genfscon sysfs "/devices/platform/soc/soc:qcom,pmic_glink/soc:qcom,pmic_glink:qcom,ucsi/power_supply/ucsi-source-psy-soc:qcom,pmic_glink:qcom,ucsi2/wakeup" (u object_r sysfs_wakeup ((s0) (s0))))
(genfscon sysfs "/devices/platform/soc/soc:qcom,pmic_glink/soc:qcom,pmic_glink:qcom,ucsi/power_supply/ucsi-source-psy-soc:qcom,pmic_glink:qcom,ucsi2/type" (u object_r sysfs_batteryinfo ((s0) (s0))))
(genfscon sysfs "/devices/platform/soc/soc:qcom,pmic_glink/soc:qcom,pmic_glink:qcom,ucsi/power_supply/ucsi-source-psy-soc:qcom,pmic_glink:qcom,ucsi2/online" (u object_r sysfs_batteryinfo ((s0) (s0))))
EOF
}

run_reboot() {
  local label="$1" fault="$2" expected_rc="$3"
  reset_fixture
  unset FAKE_ADB_CONTACT_MARKER || true
  export FAKE_ADB_FAULT="$fault"
  export FAKE_MUTATE_IMAGE="$fixture_root/odm.img"
  export FAKE_MUTATE_POLICY="$fixture_root/ucsi_policy.cil"
  set +e
  "$reboot_gate" --serial HA2C5K1V --boots 10 --settle-seconds 1 \
    --artifact-dir "$fixture_root/reboot_$label" --require-ucsi \
    --candidate-vendor-image "$fixture_root/vendor.img" \
    --candidate-odm-image "$fixture_root/odm.img" \
    --candidate-vbmeta-image "$fixture_root/vbmeta.img" \
    --ucsi-policy-cil "$fixture_root/ucsi_policy.cil" \
    --expected-vendor-fingerprint 'Lenovo/TB321FU_PRC/TB321FU:14/fixture:user/release-keys' \
    > "$fixture_root/reboot_$label.stdout" 2>&1
  rc=$?
  set -e
  [[ "$rc" == "$expected_rc" ]] || {
    echo "reboot fixture $label: expected rc $expected_rc, got $rc" >&2
    sed -n '1,160p' "$fixture_root/reboot_$label.stdout" >&2
    return 1
  }
  printf 'reboot_%s=pass_expected_rc_%s\n' "$label" "$expected_rc"
}

run_interaction() {
  local label="$1" fault="$2" scenario="$3" expected_rc="$4" contract="${5:-post_fix}"
  local contract_args=(--ucsi-policy-cil "$fixture_root/ucsi_policy.cil")
  reset_fixture
  unset FAKE_ADB_CONTACT_MARKER || true
  export FAKE_ADB_FAULT="$fault"
  if [[ "$scenario" == folio-close-open ]]; then
    export FAKE_ADB_POWER_REASON=lid_switch
  else
    export FAKE_ADB_POWER_REASON=power_button
  fi
  if [[ "$contract" == generic ]]; then
    contract_args=(--expect-generic-negative-control)
  fi
  set +e
  "$interaction_gate" --serial HA2C5K1V --scenario "$scenario" --window-seconds 20 \
    --artifact-dir "$fixture_root/interaction_$label" \
    --candidate-vendor-image "$fixture_root/vendor.img" \
    --candidate-odm-image "$fixture_root/odm.img" \
    --candidate-vbmeta-image "$fixture_root/vbmeta.img" \
    --carrier-flash-manifest "$fixture_root/carrier_manifest.env" \
    "${contract_args[@]}" \
    --expected-vendor-fingerprint 'Lenovo/TB321FU_PRC/TB321FU:14/fixture:user/release-keys' \
    > "$fixture_root/interaction_$label.stdout" 2>&1
  rc=$?
  set -e
  [[ "$rc" == "$expected_rc" ]] || {
    echo "interaction fixture $label: expected rc $expected_rc, got $rc" >&2
    sed -n '1,160p' "$fixture_root/interaction_$label.stdout" >&2
    return 1
  }
  printf 'interaction_%s=pass_expected_rc_%s\n' "$label" "$expected_rc"
}

run_policy_preflight() {
  local label="$1" mutation="$2"
  local marker="$fixture_root/policy_${label}_adb_contacted"
  reset_fixture
  rm -f "$marker"
  case "$mutation" in
    numbered)
      printf '%s\n' '(genfscon sysfs "/devices/platform/soc/soc:qcom,pmic_glink/soc:qcom,pmic_glink:qcom,ucsi/power_supply/ucsi-source-psy-soc:qcom,pmic_glink:qcom,ucsi2/wakeup46" (u object_r sysfs_wakeup ((s0) (s0))))' \
        >> "$fixture_root/ucsi_policy.cil"
      ;;
    missing_stable)
      sed -i '/ucsi2\/wakeup"/d' "$fixture_root/ucsi_policy.cil"
      ;;
    missing_sibling)
      sed -i '/ucsi2\/type"/d' "$fixture_root/ucsi_policy.cil"
      ;;
    *) return 2 ;;
  esac
  export FAKE_ADB_FAULT=none
  export FAKE_ADB_CONTACT_MARKER="$marker"
  set +e
  "$interaction_gate" --serial HA2C5K1V --scenario baseline --window-seconds 20 \
    --artifact-dir "$fixture_root/policy_$label" \
    --candidate-vendor-image "$fixture_root/vendor.img" \
    --candidate-odm-image "$fixture_root/odm.img" \
    --candidate-vbmeta-image "$fixture_root/vbmeta.img" \
    --carrier-flash-manifest "$fixture_root/carrier_manifest.env" \
    --ucsi-policy-cil "$fixture_root/ucsi_policy.cil" \
    --expected-vendor-fingerprint 'Lenovo/TB321FU_PRC/TB321FU:14/fixture:user/release-keys' \
    > "$fixture_root/policy_$label.stdout" 2>&1
  rc=$?
  set -e
  unset FAKE_ADB_CONTACT_MARKER
  [[ "$rc" == 2 && ! -e "$marker" ]] || {
    echo "policy fixture $label: expected pre-device rc 2, got rc $rc contacted=$([[ -e "$marker" ]] && printf yes || printf no)" >&2
    sed -n '1,120p' "$fixture_root/policy_$label.stdout" >&2
    return 1
  }
  printf 'policy_%s=pass_pre_device_rc_2\n' "$label"
}

run_manifest_preflight() {
  local label="$1" mutation="$2"
  local marker="$fixture_root/manifest_${label}_adb_contacted"
  reset_fixture
  rm -f "$marker"
  case "$mutation" in
    wrong_vbmeta_path)
      sed -i 's/^write_3_image=.*/write_3_image=vendor.img/' "$fixture_root/carrier_manifest.env"
      ;;
    wrong_vbmeta_hash)
      sed -i 's/^write_3_sha256=.*/write_3_sha256=ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff/' "$fixture_root/carrier_manifest.env"
      ;;
    wrong_slot)
      sed -i 's/^target_slot=.*/target_slot=b/' "$fixture_root/carrier_manifest.env"
      ;;
    duplicate_write_3_hash)
      sed -n 's/^write_3_sha256=/write_3_sha256=/p' "$fixture_root/carrier_manifest.env" >> "$fixture_root/carrier_manifest.env"
      ;;
    *) return 2 ;;
  esac
  export FAKE_ADB_FAULT=none
  export FAKE_ADB_CONTACT_MARKER="$marker"
  set +e
  "$interaction_gate" --serial HA2C5K1V --scenario baseline --window-seconds 20 \
    --artifact-dir "$fixture_root/manifest_$label" \
    --candidate-vendor-image "$fixture_root/vendor.img" \
    --candidate-odm-image "$fixture_root/odm.img" \
    --candidate-vbmeta-image "$fixture_root/vbmeta.img" \
    --carrier-flash-manifest "$fixture_root/carrier_manifest.env" \
    --ucsi-policy-cil "$fixture_root/ucsi_policy.cil" \
    --expected-vendor-fingerprint 'Lenovo/TB321FU_PRC/TB321FU:14/fixture:user/release-keys' \
    > "$fixture_root/manifest_$label.stdout" 2>&1
  rc=$?
  set -e
  unset FAKE_ADB_CONTACT_MARKER
  [[ "$rc" == 2 && ! -e "$marker" ]] || {
    echo "manifest fixture $label: expected pre-device rc 2, got rc $rc contacted=$([[ -e "$marker" ]] && printf yes || printf no)" >&2
    sed -n '1,120p' "$fixture_root/manifest_$label.stdout" >&2
    return 1
  }
  printf 'manifest_%s=pass_pre_device_rc_2\n' "$label"
}

run_reboot good none 0
run_reboot two_entries two_entries 1
run_reboot wakeup_count wakeup_count 1
run_reboot missing_index missing_index 1
run_reboot unknown_dir unknown_dir 1
run_reboot readable_child readable_child 1
run_reboot sibling_overcapture sibling_overcapture 1
run_reboot uevent_missing uevent_missing 1
run_reboot focused_avc focused_avc 1
run_reboot kwl_missing kwl_missing 1
run_reboot kwl_duplicate kwl_duplicate 1
run_reboot system_suspend_missing system_suspend_missing 1
run_reboot mutate_hash mutate_hash 1
run_reboot mutate_policy mutate_policy 1

run_interaction good none baseline 0
run_interaction two_entries two_entries baseline 1
run_interaction unknown_dir unknown_dir baseline 1
run_interaction readable_child readable_child baseline 1
run_interaction wrong_child_context wrong_child_context baseline 1
run_interaction sibling_overcapture sibling_overcapture baseline 1
run_interaction wrong_dir_mode wrong_dir_mode baseline 1
run_interaction pre_fix_rejected pre_fix_signature baseline 1
run_interaction pre_fix_generic_control pre_fix_signature baseline 0 generic
run_interaction uevent_missing uevent_missing baseline 1
run_interaction system_suspend_missing system_suspend_missing baseline 1
run_interaction suspend_exercised none suspend-resume 0
run_interaction no_suspend_transition no_suspend_transition suspend-resume 1
run_interaction power_format_drift power_format_drift suspend-resume 1
run_interaction kwl_decrease kwl_decrease suspend-resume 1
run_interaction kwl_missing kwl_missing suspend-resume 1
run_interaction kwl_duplicate kwl_duplicate suspend-resume 1
run_interaction boot_mismatch boot_mismatch suspend-resume 1
run_interaction focused_avc focused_avc suspend-resume 1
run_interaction folio_lid_disconnect_return none folio-close-open 0
run_interaction folio_wrong_sleep_reason wrong_lid_reason folio-close-open 1
run_interaction folio_lid_sleep_without_wake folio_asleep_after folio-close-open 1
run_interaction folio_lid_unchanged_wake_time folio_wake_unchanged folio-close-open 1
run_interaction usb_observer none usb-attach-detach 0
run_interaction usb_frozen_numeric_observer kwl_frozen usb-attach-detach 0
run_interaction usb_missing_remove usb_missing_remove usb-attach-detach 1
run_interaction usb_missing_add usb_missing_add usb-attach-detach 1
run_interaction usb_reversed_order usb_reversed_order usb-attach-detach 1
run_interaction usb_outside_window usb_outside_window usb-attach-detach 1
run_interaction usb_two_removes_no_add usb_two_removes_no_add usb-attach-detach 1
run_interaction usb_missing_connected_transition usb_missing_connected_transition usb-attach-detach 1
run_interaction usb_kwl_name_mismatch kwl_name_mismatch usb-attach-detach 1
run_interaction usb_kwl_decrease kwl_decrease usb-attach-detach 1

run_policy_preflight numbered_rule numbered
run_policy_preflight missing_stable_prefix missing_stable
run_policy_preflight missing_sibling_override missing_sibling
run_manifest_preflight wrong_vbmeta_path wrong_vbmeta_path
run_manifest_preflight wrong_vbmeta_hash wrong_vbmeta_hash
run_manifest_preflight wrong_slot wrong_slot
run_manifest_preflight duplicate_write_3_hash duplicate_write_3_hash

printf 'classification=tb321fu_ucsi_gate_fixture_tests_pass\n'
