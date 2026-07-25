#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: tb321fu_wifi_ipv6_ndp_mechanism_closeout.sh \
  --soak-dir DIR --output-dir DIR [options]

Options:
  --soak-dir DIR                  Existing IPv6/NDP soak artifact.
  --output-dir DIR                New host-only closeout artifact.
  --minimum-elapsed-seconds N     Required sampled window (default: 18000).
  --minimum-address-renewals N    Required IPv6 valid-lifetime renewals
                                  (default: 2).
  --minimum-router-renewals N     Required RA default-route lifetime renewals
                                  (default: 4).
  -h, --help                      Show this help.

Fail-closed host-only evaluator for a mechanism-bounded prefix of
tb321fu_wifi_ipv6_ndp_soak.sh output. It never invokes adb or fastboot and
does not change the input artifact or a device.

A deliberately shortened source soak is accepted only when its sole recorded
failure is monitor_interrupted, every sampled row is a positive screen-off
result from one completed slot-A boot, and the captured address and router
lifetimes prove repeated RA/SLAAC renewal cycles.
EOF
}

soak_dir=""
output_dir=""
minimum_elapsed_seconds=18000
minimum_address_renewals=2
minimum_router_renewals=4

while [[ $# -gt 0 ]]; do
  case "$1" in
    --soak-dir) soak_dir="${2:?missing --soak-dir value}"; shift 2 ;;
    --output-dir) output_dir="${2:?missing --output-dir value}"; shift 2 ;;
    --minimum-elapsed-seconds)
      minimum_elapsed_seconds="${2:?missing --minimum-elapsed-seconds value}"
      shift 2
      ;;
    --minimum-address-renewals)
      minimum_address_renewals="${2:?missing --minimum-address-renewals value}"
      shift 2
      ;;
    --minimum-router-renewals)
      minimum_router_renewals="${2:?missing --minimum-router-renewals value}"
      shift 2
      ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ -z "$soak_dir" || -z "$output_dir" ]]; then
  echo "--soak-dir and --output-dir are required" >&2
  exit 2
fi
for numeric_value in \
  "$minimum_elapsed_seconds" \
  "$minimum_address_renewals" \
  "$minimum_router_renewals"; do
  if [[ ! "$numeric_value" =~ ^[0-9]+$ ]]; then
    echo "minimum values must be non-negative integers" >&2
    exit 2
  fi
done
if (( minimum_elapsed_seconds == 0 )); then
  echo "--minimum-elapsed-seconds must be greater than zero" >&2
  exit 2
fi

soak_dir="$(realpath -m "$soak_dir")"
output_dir="$(realpath -m "$output_dir")"
if [[ "$soak_dir" == "$output_dir" ]]; then
  echo "--output-dir must differ from --soak-dir" >&2
  exit 2
fi
if [[ -d "$output_dir" ]] &&
   [[ -n "$(find "$output_dir" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]]; then
  echo "--output-dir must be new or empty: $output_dir" >&2
  exit 2
fi
mkdir -p "$output_dir"

checks_run=0
checks_passed=0
failures=()

record_check() {
  local name="$1"
  local result="$2"
  local detail="$3"
  checks_run=$((checks_run + 1))
  if [[ "$result" == "pass" ]]; then
    checks_passed=$((checks_passed + 1))
  fi
  printf '%s|%s|%s\n' "$name" "$result" "$detail" >> "$output_dir/checks.psv"
}

pass_check() {
  record_check "$1" "pass" "$2"
}

fail_check() {
  failures+=("${1}_${2}")
  record_check "$1" "fail" "$2"
}

read_key() {
  local key="$1"
  local file="$2"
  awk -F= -v wanted="$key" '
    $1 == wanted {
      sub(/^[^=]*=/, "")
      print
      exit
    }
  ' "$file" 2>/dev/null || true
}

summary_file="$soak_dir/summary.env"
timeline_file="$soak_dir/timeline.psv"
expected_header="sample|elapsed_s|collector_rc|classification|device_ping6|device_curl6|host_ipv6|host_ping6_tb|host_neighbor|boot_id|boot_completed|slot|interactive|wakefulness|deviceidle_deep|deviceidle_light"

if [[ -f "$summary_file" ]]; then
  pass_check "source_summary" "present"
else
  fail_check "source_summary" "missing"
fi
if [[ -f "$timeline_file" ]]; then
  pass_check "source_timeline" "present"
else
  fail_check "source_timeline" "missing"
fi

source_status="$(read_key status "$summary_file")"
source_classification="$(read_key classification "$summary_file")"
source_failure_reasons="$(read_key failure_reasons "$summary_file")"
source_sample_count="$(read_key sample_count "$summary_file")"
source_positive_samples="$(read_key positive_samples "$summary_file")"
source_failed_samples="$(read_key failed_samples "$summary_file")"
source_inconclusive_samples="$(read_key inconclusive_samples "$summary_file")"
source_screen_off_samples="$(read_key screen_off_samples "$summary_file")"
source_screen_on_samples="$(read_key screen_on_samples "$summary_file")"
source_require_screen_off="$(read_key require_screen_off "$summary_file")"
source_baseline_boot_id="$(read_key baseline_boot_id "$summary_file")"
source_baseline_slot="$(read_key baseline_slot "$summary_file")"
source_baseline_boot_completed="$(read_key baseline_boot_completed "$summary_file")"
source_elapsed_seconds="$(read_key elapsed_seconds "$summary_file")"

source_state_ok="no"
if [[ "$source_status" == "pass" &&
      "$source_failure_reasons" == "none" ]]; then
  source_state_ok="yes"
elif [[ "$source_status" == "interrupted" &&
        "$source_classification" == "wifi_ipv6_ndp_soak_interrupted" &&
        "$source_failure_reasons" == "monitor_interrupted" ]]; then
  source_state_ok="yes"
fi
if [[ "$source_state_ok" == "yes" ]]; then
  pass_check "source_termination_boundary" \
    "${source_status}_${source_failure_reasons}"
else
  fail_check "source_termination_boundary" \
    "unexpected_${source_status:-missing}_${source_failure_reasons:-missing}"
fi

if [[ "$source_sample_count" =~ ^[1-9][0-9]*$ &&
      "$source_positive_samples" == "$source_sample_count" &&
      "$source_failed_samples" == "0" &&
      "$source_inconclusive_samples" == "0" &&
      "$source_screen_off_samples" == "$source_sample_count" &&
      "$source_screen_on_samples" == "0" &&
      "$source_require_screen_off" == "yes" ]]; then
  pass_check "source_sample_summary" \
    "positive_${source_positive_samples}_screen_off_${source_screen_off_samples}"
else
  fail_check "source_sample_summary" \
    "count_${source_sample_count:-missing}_positive_${source_positive_samples:-missing}_failed_${source_failed_samples:-missing}_inconclusive_${source_inconclusive_samples:-missing}_screen_off_${source_screen_off_samples:-missing}_screen_on_${source_screen_on_samples:-missing}_required_${source_require_screen_off:-missing}"
fi

if [[ "$source_baseline_boot_id" =~ ^[0-9a-f-]{36}$ &&
      "$source_baseline_slot" == "_a" &&
      "$source_baseline_boot_completed" == "1" ]]; then
  pass_check "source_boot_boundary" \
    "${source_baseline_boot_id}_slot_a_completed"
else
  fail_check "source_boot_boundary" \
    "${source_baseline_boot_id:-missing}_${source_baseline_slot:-missing}_${source_baseline_boot_completed:-missing}"
fi

timeline_row_count=0
last_sample_elapsed=0
timeline_errors="$output_dir/timeline_errors.psv"
: > "$timeline_errors"
if [[ -f "$timeline_file" ]] &&
   [[ "$(head -n 1 "$timeline_file")" == "$expected_header" ]]; then
  pass_check "timeline_header" "exact"
  awk -F'|' \
    -v baseline_boot_id="$source_baseline_boot_id" \
    -v errors="$timeline_errors" '
      NR == 1 { next }
      {
        expected_sample = NR - 2
        if (NF != 16) {
          print expected_sample "|field_count|" NF >> errors
          next
        }
        if ($1 !~ /^[0-9]+$/ || $1 + 0 != expected_sample)
          print expected_sample "|sample_index|" $1 >> errors
        if ($2 !~ /^[0-9]+$/) {
          print expected_sample "|elapsed|" $2 >> errors
        } else {
          current_elapsed = $2 + 0
          if (rows > 0 && current_elapsed <= previous_elapsed)
            print expected_sample "|elapsed_not_increasing|" $2 >> errors
          previous_elapsed = current_elapsed
        }
        if ($3 != "0")
          print expected_sample "|collector_rc|" $3 >> errors
        if ($4 != "wifi_ipv6_ndp_positive")
          print expected_sample "|classification|" $4 >> errors
        for (i = 5; i <= 8; i++)
          if ($i != "pass")
            print expected_sample "|probe_" i "|" $i >> errors
        if ($9 !~ /^(REACHABLE|STALE|DELAY|PROBE)$/)
          print expected_sample "|neighbor|" $9 >> errors
        if ($10 != baseline_boot_id)
          print expected_sample "|boot_id|" $10 >> errors
        if ($11 != "1")
          print expected_sample "|boot_completed|" $11 >> errors
        if ($12 != "_a")
          print expected_sample "|slot|" $12 >> errors
        if ($14 !~ /^(Asleep|Dozing)$/)
          print expected_sample "|wakefulness|" $14 >> errors
        rows++
        last_elapsed = $2
      }
      END {
        print rows + 0 "|" last_elapsed + 0
      }
    ' "$timeline_file" > "$output_dir/timeline_counts.psv"
  IFS='|' read -r timeline_row_count last_sample_elapsed \
    < "$output_dir/timeline_counts.psv"
  if [[ ! -s "$timeline_errors" &&
        "$timeline_row_count" == "$source_sample_count" ]]; then
    pass_check "timeline_rows" \
      "exact_${timeline_row_count}_all_positive_screen_off"
  else
    fail_check "timeline_rows" \
      "rows_${timeline_row_count}_summary_${source_sample_count:-missing}_errors_$(wc -l < "$timeline_errors")"
  fi
else
  fail_check "timeline_header" "missing_or_mismatch"
fi

if [[ "$source_elapsed_seconds" =~ ^[0-9]+$ &&
      "$last_sample_elapsed" =~ ^[0-9]+$ &&
      "$source_elapsed_seconds" -ge "$minimum_elapsed_seconds" &&
      "$last_sample_elapsed" -ge "$minimum_elapsed_seconds" ]]; then
  pass_check "bounded_elapsed" \
    "summary_${source_elapsed_seconds}_last_sample_${last_sample_elapsed}_minimum_${minimum_elapsed_seconds}"
else
  fail_check "bounded_elapsed" \
    "summary_${source_elapsed_seconds:-missing}_last_sample_${last_sample_elapsed:-missing}_minimum_${minimum_elapsed_seconds}"
fi

sample_file_errors="$output_dir/sample_file_errors.psv"
address_lifetimes="$output_dir/address_valid_lifetimes.psv"
router_lifetimes="$output_dir/router_lifetimes.psv"
: > "$sample_file_errors"
: > "$address_lifetimes"
: > "$router_lifetimes"

if [[ "$source_sample_count" =~ ^[1-9][0-9]*$ ]]; then
  for ((sample_index = 0; sample_index < source_sample_count; sample_index++)); do
    sample_name="$(printf 'sample_%05d' "$sample_index")"
    sample_dir="$soak_dir/$sample_name"
    sample_summary="$sample_dir/summary.env"
    address_file="$sample_dir/device_ip6_addr_wlan0.txt"
    route_file="$sample_dir/device_ip6_route_table_all.txt"

    if [[ ! -f "$sample_summary" ||
          ! -f "$address_file" ||
          ! -f "$route_file" ]]; then
      printf '%s|missing_required_file\n' "$sample_name" >> "$sample_file_errors"
      continue
    fi

    sample_classification="$(read_key classification "$sample_summary")"
    sample_boot_id="$(read_key device_boot_id "$sample_summary")"
    sample_boot_completed="$(read_key device_boot_completed "$sample_summary")"
    sample_slot="$(read_key device_slot "$sample_summary")"
    sample_wakefulness="$(read_key device_power_wakefulness "$sample_summary")"
    if [[ "$sample_classification" != "wifi_ipv6_ndp_positive" ||
          "$sample_boot_id" != "$source_baseline_boot_id" ||
          "$sample_boot_completed" != "1" ||
          "$sample_slot" != "_a" ||
          ! "$sample_wakefulness" =~ ^(Asleep|Dozing)$ ]]; then
      printf '%s|summary_boundary_mismatch\n' "$sample_name" \
        >> "$sample_file_errors"
    fi

    address_lifetime="$(
      awk '
        /scope global temporary dynamic/ {
          if (getline > 0 && $1 == "valid_lft") {
            value = $2
            sub(/sec$/, "", value)
            if (value ~ /^[0-9]+$/) {
              print value
              exit
            }
          }
        }
      ' "$address_file"
    )"
    router_lifetime="$(
      awk '
        /default via .* dev wlan0 .* proto ra / {
          for (i = 1; i <= NF; i++) {
            if ($i == "expires") {
              value = $(i + 1)
              sub(/sec$/, "", value)
              if (value ~ /^[0-9]+$/) {
                print value
                exit
              }
            }
          }
        }
      ' "$route_file"
    )"
    if [[ "$address_lifetime" =~ ^[0-9]+$ ]]; then
      printf '%s|%s\n' "$sample_index" "$address_lifetime" \
        >> "$address_lifetimes"
    else
      printf '%s|address_lifetime_missing\n' "$sample_name" \
        >> "$sample_file_errors"
    fi
    if [[ "$router_lifetime" =~ ^[0-9]+$ ]]; then
      printf '%s|%s\n' "$sample_index" "$router_lifetime" \
        >> "$router_lifetimes"
    else
      printf '%s|router_lifetime_missing\n' "$sample_name" \
        >> "$sample_file_errors"
    fi
  done
fi

if [[ ! -s "$sample_file_errors" &&
      "$(wc -l < "$address_lifetimes")" == "$source_sample_count" &&
      "$(wc -l < "$router_lifetimes")" == "$source_sample_count" ]]; then
  pass_check "sample_artifacts" "exact_${source_sample_count}_complete"
else
  fail_check "sample_artifacts" \
    "errors_$(wc -l < "$sample_file_errors")_address_rows_$(wc -l < "$address_lifetimes")_router_rows_$(wc -l < "$router_lifetimes")"
fi

count_renewals() {
  awk -F'|' '
    NR == 1 {
      previous = $2
      next
    }
    {
      if ($2 > previous + 60)
        renewals++
      previous = $2
    }
    END { print renewals + 0 }
  ' "$1"
}

address_renewals="$(count_renewals "$address_lifetimes")"
router_renewals="$(count_renewals "$router_lifetimes")"
if (( address_renewals >= minimum_address_renewals )); then
  pass_check "address_lifetime_renewals" \
    "${address_renewals}_minimum_${minimum_address_renewals}"
else
  fail_check "address_lifetime_renewals" \
    "${address_renewals}_minimum_${minimum_address_renewals}"
fi
if (( router_renewals >= minimum_router_renewals )); then
  pass_check "router_lifetime_renewals" \
    "${router_renewals}_minimum_${minimum_router_renewals}"
else
  fail_check "router_lifetime_renewals" \
    "${router_renewals}_minimum_${minimum_router_renewals}"
fi

failure_count="${#failures[@]}"
failure_csv="none"
if (( failure_count > 0 )); then
  failure_csv="$(IFS=,; printf '%s' "${failures[*]}")"
fi
status="pass"
classification="wifi_ipv6_ndp_mechanism_bounded_soak_pass"
if (( failure_count > 0 )); then
  status="fail"
  classification="wifi_ipv6_ndp_mechanism_bounded_soak_fail"
fi

{
  printf 'status=%s\n' "$status"
  printf 'classification=%s\n' "$classification"
  printf 'failure_count=%s\n' "$failure_count"
  printf 'failures=%s\n' "$failure_csv"
  printf 'checks_run=%s\n' "$checks_run"
  printf 'checks_passed=%s\n' "$checks_passed"
  printf 'source_soak_dir=%s\n' "$soak_dir"
  printf 'source_status=%s\n' "${source_status:-missing}"
  printf 'source_classification=%s\n' "${source_classification:-missing}"
  printf 'source_failure_reasons=%s\n' "${source_failure_reasons:-missing}"
  printf 'sample_count=%s\n' "${source_sample_count:-missing}"
  printf 'positive_samples=%s\n' "${source_positive_samples:-missing}"
  printf 'failed_samples=%s\n' "${source_failed_samples:-missing}"
  printf 'inconclusive_samples=%s\n' "${source_inconclusive_samples:-missing}"
  printf 'screen_off_samples=%s\n' "${source_screen_off_samples:-missing}"
  printf 'screen_on_samples=%s\n' "${source_screen_on_samples:-missing}"
  printf 'source_elapsed_seconds=%s\n' "${source_elapsed_seconds:-missing}"
  printf 'last_sample_elapsed_seconds=%s\n' "$last_sample_elapsed"
  printf 'minimum_elapsed_seconds=%s\n' "$minimum_elapsed_seconds"
  printf 'address_lifetime_renewals=%s\n' "$address_renewals"
  printf 'minimum_address_renewals=%s\n' "$minimum_address_renewals"
  printf 'router_lifetime_renewals=%s\n' "$router_renewals"
  printf 'minimum_router_renewals=%s\n' "$minimum_router_renewals"
  printf 'baseline_boot_id=%s\n' "${source_baseline_boot_id:-missing}"
  printf 'baseline_slot=%s\n' "${source_baseline_slot:-missing}"
  printf 'baseline_boot_completed=%s\n' "${source_baseline_boot_completed:-missing}"
  printf 'device_access=none\n'
  printf 'device_mutation=none\n'
  printf 'physical_operations=none\n'
} > "$output_dir/summary.env"

cat "$output_dir/summary.env"
if (( failure_count > 0 )); then
  exit 1
fi
