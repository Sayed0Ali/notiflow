# ADR 0008: The background isolate stays minimal

**Status:** accepted

**Decision.** The kit ships its own top-level `@pragma('vm:entry-point')`
handlers:

- `notiflowBackgroundMessage` for FCM. It reads the
  `BackgroundSettings` that `init` saved as JSON (config, locale,
  discreet), then parses, de-dups and maybe displays.
- `notiflowBackgroundResponse` for buttons tapped without opening
  the app. It only stores the action. The app receives it on
  `backgroundActions` the next time it runs.

Neither handler uses the app's DI, router or network.

Amended by ADR 0010: an opt-in `backgroundHandler` can run button taps and
replies in the background.

**Consequences.** Apps write no background code and can't break the
isolate. If an app needs real background work later, an optional hook will
be added then.
