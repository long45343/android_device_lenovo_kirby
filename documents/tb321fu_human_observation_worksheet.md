# TB321FU human observation worksheet

Use this worksheet when a validation lane depends on physical or UI observation.
Copy the relevant section into the lane artifact's `operator_log.txt` or the
milestone document. Keep one observation block per lane.

## Header

```text
lane:
artifact:
observer:
date_time:
active_slot:
safe_path_unchanged: yes/no
device_state_before:
device_state_after:
```

## Current M9.382 BP4A pre-GApps gate

Use this compact block for the current GApps-free slot-A runtime. Record only
direct physical observations; do not infer pass from machine evidence. M9.384
already passed five machine-driven sleep/wake cycles with stable boot and
display-service identities, but it did not observe the physical panel or touch.

```text
lane: m9382-bp4a-pre-gapps-human-gate
artifact: /mnt/ssd2/tb321fu_image_backups/m9382_data_local_postmount_system_build_20260720_152620
observer:
date_time:
active_slot: _a

folio_close_open_x5: pass/fail/not-tested
folio_display_and_touch_after_each_open: pass/fail/not-tested

usb_c_accessory_type:
usb_c_attach_and_use: pass/fail/not-tested
usb_c_detach_returns_to_sane_state: pass/fail/not-tested

speaker_left_physical_result: pass/fail/reversed/not-tested
speaker_right_physical_result: pass/fail/reversed/not-tested
speaker_both_physical_result: pass/fail/not-tested
speaker_distortion_or_dropout: none/text/not-tested

lock_unlock_x5: pass/fail/not-tested
normal_ui_use_minutes:
bootanimation_recurrence: no/yes/not-tested
lenovo_logo_hang_recurrence: no/yes/not-tested
crashdump_recurrence: no/yes/not-tested

overall_result: pass/fail/not-tested
blocking_issue: none/text
notes:
```

Completed direct report, 2026-07-20:

```text
lane: m9382-bp4a-pre-gapps-human-gate
observer: user
active_slot: _a
folio_close_open_x5: pass
folio_display_and_touch_after_each_open: pass
usb_c_accessory_type: Port0 wired USB connection
usb_c_attach_and_use: pass
usb_c_detach_returns_to_sane_state: pass
speaker_left_physical_result: pass
speaker_right_physical_result: pass
speaker_both_physical_result: pass
speaker_distortion_or_dropout: none
lock_unlock_x5: pass
normal_ui_use_minutes: several
bootanimation_recurrence: no
lenovo_logo_hang_recurrence: no
crashdump_recurrence: no
overall_result: pass
blocking_issue: none_during_the_four_requested_checks
notes: The later Bluetooth scan was human-positive; BT-001 and its shutdown subtype were fixed and closed by M9.392.
```

## Camera

```text
scenario: rear-still/front-still/wide-still/video/third-party-still/third-party-video
preview_visible: yes/no
expected_lens_selected: yes/no/unknown
shutter_or_record_action_observed: yes/no
new_media_visible_in_app: yes/no
image_or_video_quality_basic: pass/fail/review
orientation_metadata_or_display: pass/fail/review
flash_or_torch_if_used: pass/fail/not-tested
user_visible_error: none/text
notes:
```

## Display and input

```text
scenario: baseline/touch-interaction/rotation/sleep-wake-display
physical_panel_on: yes/no
logical_screencap_matches_panel: yes/no/unknown
touch_basic: pass/fail
edge_touch: pass/fail/not-tested
multitouch: pass/fail/not-tested
rotation_or_orientation: pass/fail/not-supported/not-tested
sleep_wake_display_return: pass/fail/not-tested
user_visible_error: none/text
notes:
```

## Wi-Fi

```text
scenario: baseline/manual-toggle/reconnect/adb-coexistence/screenoff-retention
wifi_user_visible_state_before:
wifi_user_visible_state_after:
expected_ap_connected: yes/no
internet_ui_or_app_check: pass/fail/not-tested
usb_adb_retained: yes/no
manual_off_respected_until_user_on: yes/no/not-tested
screenoff_retention: pass/fail/not-tested
user_visible_error: none/text
notes:
```

## Power, battery, and folio

```text
scenario: baseline/suspend-resume/folio-close-open/post-resume-components
display_sleep_observed: yes/no/not-tested
wake_observed: yes/no/not-tested
unlock_required: yes/no
touch_after_resume: pass/fail/not-tested
wifi_after_resume: pass/fail/not-tested
bluetooth_after_resume: pass/fail/not-tested
camera_after_resume: pass/fail/not-tested
folio_close_behavior: pass/fail/not-tested
folio_open_behavior: pass/fail/not-tested
battery_ui_present: yes/no
user_visible_error: none/text
notes:
```

## Audio, Bluetooth, media, and mic

```text
scenario: baseline/speaker-playback/bluetooth-a2dp/media-codec/widevine-drm/mic-capture/awinic-readonly
speaker_audible: yes/no/not-tested
speaker_left_right_basic: pass/fail/review/not-tested
speaker_quality_basic: pass/fail/review/not-tested
bluetooth_headset_connected: yes/no/not-tested
bluetooth_media_audible: yes/no/not-tested
bluetooth_controls_basic: pass/fail/not-tested
widevine_security_level_reported: L1/L3/unknown/not-tested
protected_playback_or_drm_info_check: pass/fail/review/not-tested
stock_unlocked_l1_baseline_compared: yes/no/not-tested
mic_capture_audible: yes/no/not-tested
mic_capture_quality_basic: pass/fail/review/not-tested
media_playback_smooth: pass/fail/review/not-tested
user_visible_error: none/text
notes:
```

## USB

```text
scenario: baseline/no-accessory/host-hid/host-storage/accessory
physical_accessory:
attach_observed: yes/no/not-tested
android_notification_or_ui: pass/fail/not-tested
hid_input_works: pass/fail/not-tested
storage_visible_without_format: pass/fail/not-tested
detach_returns_to_sane_state: pass/fail/not-tested
charging_or_power_role_observed:
user_visible_error: none/text
notes:
```

## Apps and Google Photos

```text
scenario: photos-baseline/photos-launch/photos-permission/photos-sync/photos-passive-watch/drm-protected-playback/representative-app-launch/representative-app-network/representative-app-media/representative-app-background
representative_app_name:
representative_app_package:
photos_launches: yes/no
prompt_seen: none/text
prompt_action_taken:
media_visible_in_photos: yes/no/not-tested
permission_state_user_visible: pass/fail/review
account_or_sync_state_user_visible: pass/fail/review/not-tested
backup_or_cloud_affecting_action_taken: no/yes-describe
drm_info_or_protected_app_used: app-name/not-tested
widevine_security_level_user_visible: L1/L3/unknown/not-tested
protected_playback_visible_result: pass/fail/review/not-tested
representative_app_launch_result: pass/fail/review/not-tested
representative_app_network_result: pass/fail/review/not-tested
representative_app_media_result: pass/fail/review/not-tested
representative_app_background_result: pass/fail/review/not-tested
credential_autofill_or_secure_storage_result: pass/fail/review/not-tested
vpn_dns_filtering_or_background_service_result: pass/fail/review/not-tested
browser_role_download_or_storage_result: pass/fail/review/not-tested
ebook_or_content_rendering_result: pass/fail/review/not-tested
account_sensitive_content_exposed_in_artifact: no/yes-describe
user_visible_error: none/text
notes:
```

## Result decision

```text
lane_result: pass/fail/review
blocking_issue:
strict_log_reviewed: yes/no
artifact_summary_reviewed: yes/no
next_action:
```
