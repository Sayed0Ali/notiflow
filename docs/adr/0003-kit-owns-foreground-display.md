# ADR 0003: The kit owns foreground display

**Status:** accepted

**Decision.** iOS foreground presentation is badge only
(`setForegroundNotificationPresentationOptions(badge: true)`). On both
platforms, every foreground message goes through `DisplayDecider`. Per type
(`ForegroundPolicy`: show / inApp / silent), it becomes a local
notification, an event on the `foregroundMessages` stream, or nothing.

**Why.** iOS presentation options are global, so they can't express "show
reminders, keep chat in the app". This approach gives one policy on both
platforms and one place for de-dup.

**Consequences.**

- On iOS, a tap on a notification shown in the foreground arrives as a
  local-notification response, not through `onMessageOpenedApp`. Both map
  to the same `NotificationTap`.
- The kit downloads foreground images itself, with a timeout. If the
  download fails, the notification is shown without the image.
