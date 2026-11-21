# ADR 0009: Reminders are inexact by default

**Status:** accepted

**Decision.** Reminders use `zonedSchedule` with `inexactAllowWhileIdle`.
They are exact only when the app opts in
(`init(preferExactReminders: true)`) **and** the system allows exact
alarms. Otherwise the kit silently falls back and returns
`ScheduleResult.inexact`. Apps don't need to declare an exact-alarm
permission.

**Consequences.**

- On Android, a 9:00 reminder may arrive a few minutes late. In return
  there is no Play-policy exposure.
- The plugin's boot receiver handles reboots.
- A time-zone change is detected on resume, and reminders are rescheduled.
- Reminders are also rescheduled when the language or discreet mode
  changes, so their texts stay right.
