# ADR 0004: Privacy by default

**Status:** accepted

**Decision.**

- The **server** writes the text. Devices with `discreet = true` (the
  default) get generic text such as "لديك تذكير جديد". Details are shown
  only inside the app.
- **Android.** Server messages carry `visibility: private`. Local
  notifications are created with `NotificationVisibility.private`, or
  `secret` for secret messages.
- flutter_local_notifications has **no API for a custom public
  (lock-screen) version** of a notification. So in discreet mode the kit
  itself shows the generic title and body (`PrivacyDefaults`, per
  language) for private messages and reminders. The real text never goes
  into the notification.
- `privacy: secret` messages are never displayed by the kit. They are only
  delivered to the app.
- The app's discreet setting is synced to the backend
  (`DeviceRegistration.discreet`) and to the background isolate.

**Why.** On iOS, and on Android when the app is killed, the OS draws
notification messages before any app code runs. Only the server can keep
that text safe. Android's own "hide sensitive content" setting is off on
many phones.

**Consequences.**

- Every message type needs two templates on the server: full and discreet.
- With discreet mode on, the notification shade shows the generic text even
  while the phone is unlocked. That's the price of having no public
  version.
