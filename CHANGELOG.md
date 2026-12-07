# Changelog

## 0.2.1
- **Fix: an offline phone no longer holds the app.** `init`,
  `attachUser`, `detachUser` and `updateDevice` waited for every backoff
  retry of the device sync, so `init` could keep the app from starting for
  minutes (for example after signing out while offline). They now return
  after the first attempt; the retries go on in the background.
- **Fix: signing out while the device was being registered left it on
  the old account,** so that phone kept getting the old user's pushes.
  The registration now remembers which user it was for. If the user
  signed out meanwhile, the row is removed; if they switched accounts, it
  is moved to the new user. A sign-out during a retry wait no longer
  registers the old user again.
- `init` no longer throws when Firebase isn't set up: the failure is
  logged and the other features (local notifications, reminders) keep
  working.
- An unreadable stored background action is skipped and logged instead
  of stopping `init` halfway.
- The `clearConversation` log line names the conversation.
- Tests that count registrar retries should now wait for the background
  retries (for example with `pumpEventQueue()`).

## 0.2.0
notiflow now covers the app, the server and the tests.

- **Conversations:** `KitStyle.messaging` via `stylesByType`. Messages with
  the same `conversation` share one notification that lists the latest
  lines and their `sender`. `clearConversation()` and taps reset it.
- **Replies:** `KitAction.reply`, with the text in `NotificationTap.input`.
- **Background handler:** `init(backgroundHandler:)` runs button taps and
  replies in the background. Without it, they wait on `backgroundActions`.
- **Channels:** `sound`, `iosSound` and `timeSensitive`. Android group
  summaries.
- **`package:notiflow/testing.dart`:** `NotiflowTester` simulates pushes,
  taps, replies and registration without Firebase or a device.
- **`dart run notiflow:doctor`:** 21 checks of the Android and iOS setup, each
  with the fix.
- **`notiflow-server`** (Node, in `server/node`): `buildMessage`, `sendToDevices` and
  `planRegistration`, plus JSON Schemas for the payload and the
  registration body.
- On-device tests with patrol on an Android emulator in CI.
- `backgroundActions` is a broadcast stream: listening twice is safe, and
  early actions go to the first listener.
- pub.dev lists Android and iOS only.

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
