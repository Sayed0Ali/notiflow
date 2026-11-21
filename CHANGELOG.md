# Changelog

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
