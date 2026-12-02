# ADR 0010: Declarative styles, and an opt-in background handler

**Status:** accepted (amends ADR 0008)

**Context.** Apps need more than one notification look. The common case
is chat: one notification per conversation, with a Reply button. But
most pushes are displayed by the background isolate, which only sees the
JSON `BackgroundSettings` (ADR 0008). A Dart callback such as
`detailsFor(payload)` would run in the foreground only, so a
notification would look different depending on whether the app was open.

**Decision.**

- Looks are **declarative and serializable**, so they work the same in
  the background:
  - `stylesByType` (`KitStyle.auto` / `messaging`)
  - `KitChannel.sound` / `iosSound` / `timeSensitive`
  - `KitAction.reply`
- A conversation's latest lines are kept in the shared `KeyValueStore`
  (`ConversationStore`), so the background isolate can redraw the whole
  conversation.
- Real background work is an **opt-in hook**:
  `init(backgroundHandler: topLevelFn)`. Its callback handle is stored,
  and `notiflowBackgroundResponse` looks it up and calls it with the tap.
  If the handler is missing or throws, the action is stored as before and
  arrives on `backgroundActions`. The hook runs only for button taps and
  replies. Incoming messages still go through the minimal path.
- Discreet mode wins over style: a private chat message falls back to the
  generic text.

**Consequences.** Every look works with the app killed. Apps that need a
look notiflow doesn't offer get it as a new `KitStyle` value, not as an
escape hatch that only works sometimes. The handler can't touch app state.
That's documented, and it's the same limit as any background isolate.
