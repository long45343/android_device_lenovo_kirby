#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_content_signal_freeze.sh \
    --watch-artifact DIR \
    --output-dir DIR \
    [--allow-live]

Freeze and classify Prime content/playback signals from an existing watcher
artifact without device access. A watcher without summary.env is rejected
unless --allow-live is explicit. Live input is copied to fixed-size temporary
snapshots before filtering so the generated files are internally consistent.

This helper never treats generic Prime foreground, movie AudioTracks, video=1,
or MainActivity autoplay trailers as protected-playback evidence. It emits a
diagnostic classification only; it does not create closure-ready human fields.
USAGE
}

watch_artifact=""
output_dir=""
allow_live="0"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --watch-artifact)
      watch_artifact="${2:?missing value for --watch-artifact}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing value for --output-dir}"
      shift 2
      ;;
    --allow-live)
      allow_live="1"
      shift
      ;;
    -h|--help|help)
      usage
      exit 0
      ;;
    *)
      echo "unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

[[ -n "${watch_artifact}" ]] || {
  echo "--watch-artifact is required" >&2
  exit 2
}
[[ -n "${output_dir}" ]] || {
  echo "--output-dir is required" >&2
  exit 2
}
[[ -d "${watch_artifact}" ]] || {
  echo "watch artifact is not a directory: ${watch_artifact}" >&2
  exit 3
}

logcat_source="${watch_artifact}/logcat_stream_threadtime.txt"
foreground_source="${watch_artifact}/foreground_watch.log"
summary_source="${watch_artifact}/summary.env"
[[ -f "${logcat_source}" ]] || {
  echo "missing watcher logcat: ${logcat_source}" >&2
  exit 3
}
[[ -f "${foreground_source}" ]] || {
  echo "missing watcher foreground log: ${foreground_source}" >&2
  exit 3
}

source_state="complete"
if [[ ! -f "${summary_source}" ]]; then
  source_state="live_partial"
  [[ "${allow_live}" == "1" ]] || {
    echo "watcher is still live or incomplete; use --allow-live explicitly" >&2
    exit 4
  }
fi

if [[ -e "${output_dir}" ]]; then
  [[ -d "${output_dir}" && -z "$(find "${output_dir}" -mindepth 1 -maxdepth 1 -print -quit)" ]] || {
    echo "output directory already exists and is not empty: ${output_dir}" >&2
    exit 5
  }
else
  mkdir -p "${output_dir}"
fi

logcat_size_before="$(stat -c '%s' "${logcat_source}")"
foreground_size_before="$(stat -c '%s' "${foreground_source}")"
logcat_snapshot="${output_dir}/.logcat_snapshot.tmp"
foreground_snapshot="${output_dir}/.foreground_snapshot.tmp"

cleanup() {
  rm -f "${logcat_snapshot}" "${foreground_snapshot}"
}
trap cleanup EXIT

head -c "${logcat_size_before}" "${logcat_source}" >"${logcat_snapshot}"
head -c "${foreground_size_before}" "${foreground_source}" >"${foreground_snapshot}"

count_lines() {
  local pattern="$1"
  local file="$2"
  local value
  value="$(rg -c -- "${pattern}" "${file}" 2>/dev/null || true)"
  printf '%s' "${value:-0}"
}

count_occurrences() {
  local literal="$1"
  local file="$2"
  awk -v needle="${literal}" '
    {
      line = $0
      while ((pos = index(line, needle)) != 0) {
        count++
        line = substr(line, pos + length(needle))
      }
    }
    END { print count + 0 }
  ' "${file}"
}

filter_or_empty() {
  local pattern="$1"
  local source="$2"
  local destination="$3"
  rg -- "${pattern}" "${source}" >"${destination}" || :
}

filter_or_empty \
  'Start \[AmazonVideoPlayer for VideoSpecification\{' \
  "${logcat_snapshot}" \
  "${output_dir}/video_specifications.txt"
filter_or_empty \
  'Selected streams:' \
  "${logcat_snapshot}" \
  "${output_dir}/selected_streams.txt"
filter_or_empty \
  'MediaDrm|DrmHal|Widevine|CryptoHal|opened_security_level|opened security level|openSession|setMediaDrmSession' \
  "${logcat_snapshot}" \
  "${output_dir}/content_drm_signals.txt"
filter_or_empty \
  'TB321FU_LAYER_TRACE.*(secure=1|protected=1)|TB321FU_COMMIT.*secure_video_layers=[1-9]|TB321FU_SECURE_VIDEO exempted from client fallback' \
  "${logcat_snapshot}" \
  "${output_dir}/display_secure_signals.txt"
filter_or_empty \
  'TB321FU_LAYER_TRACE.*video=1' \
  "${logcat_snapshot}" \
  "${output_dir}/video_layer_signals.txt"

awk '
  /^# / { stamp = $0 }
  /com\.amazon\.avod\.thirdpartyclient/ {
    if (stamp != last_stamp) {
      print stamp
      last_stamp = stamp
    }
    print
  }
' "${foreground_snapshot}" >"${output_dir}/prime_foreground_samples.txt"

video_spec_count="$(count_lines 'Start \[AmazonVideoPlayer for VideoSpecification\{' "${logcat_snapshot}")"
trailer_spec_count="$(count_lines 'Start \[AmazonVideoPlayer for VideoSpecification\{.*contentType=Trailer' "${logcat_snapshot}")"
autoplay_spec_count="$(count_lines 'Start \[AmazonVideoPlayer for VideoSpecification\{.*playbackExperiences=\[Autoplay\]' "${logcat_snapshot}")"
nontrailer_spec_count="$(awk '
  /Start \[AmazonVideoPlayer for VideoSpecification\{/ && !/contentType=Trailer/ { count++ }
  END { print count + 0 }
' "${logcat_snapshot}")"
selected_stream_count="$(count_lines 'Selected streams:' "${logcat_snapshot}")"
encrypted_true_count="$(count_occurrences '"IsContentEncrypted":true' "${logcat_snapshot}")"
encrypted_false_count="$(count_occurrences '"IsContentEncrypted":false' "${logcat_snapshot}")"
default_key_null_count="$(count_occurrences '"DefaultKeyId":null' "${logcat_snapshot}")"
default_key_nonnull_count="$(
  (rg -o '"DefaultKeyId":"[^"]+"' "${logcat_snapshot}" 2>/dev/null || true) |
    wc -l |
    tr -d ' '
)"
player_activity_sample_count="$(count_lines 'com\.amazon\.avod\.thirdpartyclient/com\.amazon\.avod\.app\.PlayerActivity' "${foreground_snapshot}")"
prime_foreground_sample_count="$(count_lines 'com\.amazon\.avod\.thirdpartyclient' "${foreground_snapshot}")"
video_layer_count="$(count_lines 'TB321FU_LAYER_TRACE.*video=1' "${logcat_snapshot}")"
secure_layer_count="$(count_lines 'TB321FU_LAYER_TRACE.*secure=1' "${logcat_snapshot}")"
protected_layer_count="$(count_lines 'TB321FU_LAYER_TRACE.*protected=1' "${logcat_snapshot}")"
secure_commit_count="$(count_lines 'TB321FU_COMMIT.*secure_video_layers=[1-9]' "${logcat_snapshot}")"
exemption_count="$(count_lines 'TB321FU_SECURE_VIDEO exempted from client fallback' "${logcat_snapshot}")"
content_drm_playback_signal_count="$(count_lines 'opened_security_level|opened security level|MediaDrm.*openSession|DrmHal.*openSession|Widevine.*(openSession|security level)|CryptoHal.*setMediaDrmSession' "${logcat_snapshot}")"

explicit_protected_signal_count=$((
  encrypted_true_count +
  default_key_nonnull_count +
  secure_layer_count +
  protected_layer_count +
  secure_commit_count +
  content_drm_playback_signal_count
))

classification="prime_content_signal_no_prime_foreground"
if (( prime_foreground_sample_count > 0 && explicit_protected_signal_count > 0 )); then
  classification="prime_protected_content_signal_present"
elif (( player_activity_sample_count > 0 )); then
  classification="prime_player_activity_without_positive_protected_signal"
elif (( prime_foreground_sample_count > 0 && video_spec_count > 0 )); then
  classification="prime_foreground_unprotected_or_unqualified_content_only"
elif (( prime_foreground_sample_count > 0 )); then
  classification="prime_foreground_without_content_signal"
fi

logcat_sha256="$(sha256sum "${logcat_snapshot}" | awk '{print $1}')"
foreground_sha256="$(sha256sum "${foreground_snapshot}" | awk '{print $1}')"
summary_sha256="missing"
if [[ -f "${summary_source}" ]]; then
  summary_sha256="$(sha256sum "${summary_source}" | awk '{print $1}')"
fi
logcat_size_after="$(stat -c '%s' "${logcat_source}")"
foreground_size_after="$(stat -c '%s' "${foreground_source}")"

cat >"${output_dir}/summary.env" <<EOF
timestamp=$(date -Is)
classification=${classification}
evidence_use=diagnostic_content_signal_freeze_only
watch_artifact=${watch_artifact}
source_state=${source_state}
source_summary_sha256=${summary_sha256}
source_logcat_prefix_bytes=${logcat_size_before}
source_logcat_prefix_sha256=${logcat_sha256}
source_logcat_size_after_freeze=${logcat_size_after}
source_foreground_prefix_bytes=${foreground_size_before}
source_foreground_prefix_sha256=${foreground_sha256}
source_foreground_size_after_freeze=${foreground_size_after}
video_specification_count=${video_spec_count}
video_specification_trailer_count=${trailer_spec_count}
video_specification_autoplay_count=${autoplay_spec_count}
video_specification_nontrailer_count=${nontrailer_spec_count}
selected_stream_count=${selected_stream_count}
selected_stream_encrypted_true_count=${encrypted_true_count}
selected_stream_encrypted_false_count=${encrypted_false_count}
default_key_id_nonnull_count=${default_key_nonnull_count}
default_key_id_null_count=${default_key_null_count}
player_activity_sample_count=${player_activity_sample_count}
prime_foreground_sample_count=${prime_foreground_sample_count}
video_layer_signal_count=${video_layer_count}
secure_layer_signal_count=${secure_layer_count}
protected_layer_signal_count=${protected_layer_count}
secure_commit_signal_count=${secure_commit_count}
secure_video_exemption_signal_count=${exemption_count}
content_drm_playback_signal_count=${content_drm_playback_signal_count}
explicit_protected_signal_count=${explicit_protected_signal_count}
fail_closed_rule=prime_foreground_without_explicit_protected_signal_is_not_protected_playback_evidence
trailer_rule=trailer_autoplay_or_encrypted_false_is_not_protected_playback_evidence
device_operation=none_offline_existing_artifact_read_only
EOF

(
  cd "${output_dir}"
  find . -maxdepth 1 -type f ! -name SHA256SUMS -printf '%P\n' |
    LC_ALL=C sort |
    xargs -r sha256sum >SHA256SUMS
)

cat "${output_dir}/summary.env"
