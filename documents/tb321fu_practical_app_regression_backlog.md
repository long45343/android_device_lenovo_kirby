# TB321FU practical app regression backlog

This backlog tracks issues found while validating the practical representative
app set from M8.183:

- 1Password
- Amazon Prime Video
- Firefox
- AdGuard
- Amazon Kindle

Use this only for app-observed regressions that may indicate a TB321FU
LineageOS platform, device, vendor, policy, media, network, power, or permission
problem. Do not use it for account credentials, paid-content status,
notification body content, cloud content, or app-service outages.

## Evidence rules

- Use one app/scenario/subsystem per backlog row.
- Link the artifact directory, milestone note, or triage report.
- Keep account-sensitive content out of artifacts and notes.
- Carry uncertain findings as `review`, not `confirmed`.
- Do not mark fixed until a focused post-fix artifact or human observation
  proves the exact failing scenario.

## Status values

- `review`: candidate issue needs human/artifact review before acceptance.
- `todo`: issue is accepted as a TB321FU investigation or fix candidate.
- `investigating`: owner is collecting narrowed evidence.
- `fix-staged`: a source/config/tooling fix exists but is not runtime-proven.
- `validation-pending`: fix is ready for focused runtime validation.
- `fixed`: focused evidence proves the original scenario is fixed.
- `wontfix-app`: evidence points to app/service/account behavior, not platform.
- `parked`: blocked by unavailable account/device/app/external condition.

## Backlog

| id | app | package | scenario | subsystem | status | evidence | user-visible issue | proposed fix or next evidence | owner note |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| PAPP-001 | Amazon Prime Video / AdGuard-DNS interaction | `com.amazon.avod.thirdpartyclient` / `com.adguard.android` / local DNS | Prime load stops before player while YouTube works; primary Wi-Fi DNS returns null-address answers for Amazon/A2Z endpoints | network / DNS filtering / practical-app interaction | review | M9.039 `/mnt/ssd2/tb321fu_image_backups/m9039_prime_load_failure_snapshot_20260718_002103`; M9.040 `/mnt/ssd2/tb321fu_image_backups/m9040_prime_dns_resolver_comparison_20260718_003329` | Prime video does not load properly; app remains in `MainActivity` before playback | Allowlist or bypass `192.168.200.10` filtering for Prime/Amazon/A2Z endpoints, then retest under M9.027/M9.035 watcher and collect post-bypass playback evidence | Current evidence points to external/local DNS filtering rather than TB321FU display/composer/DRM code; do not mark fixed until post-bypass artifact proves Prime reaches playback |

## Subsystem routing guide

| app | likely subsystem buckets |
| --- | --- |
| 1Password | credential provider, autofill, biometric/unlock, secure storage, accessibility, overlay, background service, network |
| Amazon Prime Video | Widevine/DRM, protected playback, hardware decode, audio route, display/orientation, network, suspend/resume |
| Firefox | browser rendering, WebView-like behavior, network, downloads, media playback, storage picker, file permissions, background behavior |
| AdGuard | VPN, DNS/filtering, always-on/background service, network validation, battery optimization, boot persistence |
| Amazon Kindle | storage/media access, account/sync, downloads, DRM/content rendering, display/orientation, suspend/resume |
