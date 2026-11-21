# ADR 0002: Official plugins and a thin layer

**Status:** accepted

**Decision.** Build on firebase_messaging and flutter_local_notifications
only.

- Not awesome_notifications. It can't run beside
  flutter_local_notifications, and it moves FCM behind its own add-on just
  as FCM itself is changing.
- No all-in-one FCM helper packages. They add a dependency without the
  parts we need: the routing gate, registrar sync and the privacy policy.

`app_settings` was planned for "Open settings" but is **not used**.
flutter_local_notifications 23 already has `openAppNotificationSettings`.

**Consequences.** We own about 1.5k lines and their tests. Plugin upgrades
touch only `lib/src/platform/` and `lib/src/background/`.
