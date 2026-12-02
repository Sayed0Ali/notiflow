# Changelog

## 0.1.0
First release.

- Migration from FCM tokens: `init(legacyToken:)` and
  `DeviceRegistration.replacesToken` / `replacesInstallationId`, so the
  backend can replace old rows in one upsert and a phone isn't notified
  twice. Guide: `doc/migrating-from-tokens.md`.
- `Notiflow` facade: `init` before `runApp`, permission flow with
  `permanentlyDenied` and `openSystemSettings`, topics, `updateDevice`,
  `updateConfig`.
- Registration by Firebase Installation ID (`register()` / `onRegistered`),
  synced to your backend through `DeviceRegistrar` with retries, backoff with
  jitter, a 7-day heartbeat and account switching.
- Foreground policy per type (show / inApp / silent) on both platforms, with
  the `foregroundMessages` stream.
- Taps from the background, a killed app and local notifications become one
  `NotificationTap`. A routing gate (`setRoutingReady`) holds one pending tap;
  a push is routed once.
- Notification buttons (`KitAction`), handled in the background or routed;
  background actions arrive on `backgroundActions`.
- Discreet mode: generic text for private messages and reminders, Android
  visibility `private`.
- Reminders (daily, weekly, once): inexact by default, rescheduled on
  time-zone, language and discreet changes.
- A background handler you don't write.
- README, Arabic quick start, ADRs, an example app and CI.

## 0.1.0-dev.2
- Payload schema v1: `NotificationPayload` and a `PayloadParser` that never
  throws (warnings instead).
- `NotificationConfig` (channels, channel per type, privacy defaults) and
  `ForegroundPolicy` (show / inApp / silent per type or type prefix).
- `DisplayDecider`: one pure decision per message (show, forward to the app,
  left to the OS, drop with a reason).
- `SeenMessages`: de-dup across isolates and restarts; stable local ids.

## 0.1.0-dev.1
- Package skeleton: pinned dependencies, lints, check scripts.
