# Architecture

notiflow is a policy layer between two official plugins and your app. The
plugins do the platform work; the kit decides what to show, when to route
and what to tell your backend.

```
                         your app
  NotificationRouter    DeviceRegistrar    NotificationObserver   (you implement)
          ▲                    ▲                    ▲
          │                    │                    │
  Notiflow (facade: lib/src/notiflow_facade.dart)
    ├─ MessagePipeline   PayloadParser → SeenMessages → DisplayDecider
    ├─ PendingTapQueue   routing gate, routed-once memory
    ├─ RegistrationSync  snapshot, retries, weekly heartbeat
    └─ ReminderScheduler local time, inexact by default
          │
  gateways (lib/src/platform)
    firebase_messaging · flutter_local_notifications · shared_preferences · timezone
```

## Layers

| Folder | Role | Uses plugins? |
| --- | --- | --- |
| `payload/` | Schema v1, `PayloadParser` (never throws) | no |
| `config/` | `NotificationConfig`, `ForegroundPolicy`, type-prefix lookup | no |
| `display/` | `DisplayDecider` (pure decision), `SeenMessages` (de-dup), `MessagePipeline` | no |
| `routing/` | `NotificationTap`, `PendingTapQueue` | no |
| `registration/` | `DeviceRegistration`, `RegistrationSync`, `RetryPolicy` | no |
| `schedule/` | `Reminder`, `ReminderScheduler` | `timezone` only |
| `platform/` | Gateways: the only code that calls plugin APIs | yes |
| `background/` | Top-level entry points for the background isolate | yes |

Everything above `platform/` is tested with fakes (`test/support`). A plugin
upgrade touches only `platform/` and `background/`.

## Flows

**Foreground message.** `onMessage` → parse → de-dup → expiry → policy.
`show` becomes a local notification on the type's channel. `inApp` and
`silent` go to `foregroundMessages`. The observer gets the events.

**Background message (Android isolate).** `notiflowBackgroundMessage`
reads the `BackgroundSettings` that `init` saved (config, locale, discreet
mode), then runs the same pipeline. No app code, DI or network runs there.

**Tap.** Push taps (`getInitialMessage`, `onMessageOpenedApp`) and local
taps (the launch response and the response callback) become one
`NotificationTap` and go into the `PendingTapQueue`. The queue holds one
tap (latest wins) until `setRoutingReady(true)`. A push is routed once per
message id, and that memory survives restarts.

**Registration.** Permission granted → (iOS: wait for the APNs token) →
`register()` → `onRegistered(fid)`. `RegistrationSync` then compares a
stored snapshot of `{fid, user, locale, timezone, discreet, pushEnabled,
appVersion}`. If something changed, or 7 days passed, and a user is
attached, it calls `DeviceRegistrar.register` and retries with backoff and
jitter. Callers (`init`, `attachUser`, `detachUser`, `updateDevice`) wait
for the first attempt only; the retries run in the background, so an
offline phone never holds startup or sign-out. The user a call was made
for is remembered: if they sign out or switch while the backend answers,
the row is removed (or moved to the new user) instead of being kept.
Topics are re-subscribed when the FID changes.

## Decisions

See [adr/](adr/): FID registration, plugins plus a thin layer, foreground
display, privacy, server-side localization, session-bound devices, the
pending-tap queue, the minimal background isolate and inexact reminders.
