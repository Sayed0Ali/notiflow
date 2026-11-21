# ADR 0007: Pending-tap queue

**Status:** accepted

**Decision.**

- The queue has one slot, and the latest tap wins.
- The gate starts **closed**. The app opens it with
  `setRoutingReady(true)` once the splash is done, the session is known
  and the app is unlocked. It closes the gate when App Lock engages.
- When the gate opens, the slot is delivered once to
  `NotificationRouter.open` and cleared.
- Each routed push id is stored, so a hot restart or a repeated
  `getInitialMessage` can't route it twice. Local taps aren't remembered,
  because they can repeat (a daily reminder).

**Why one slot.** Two taps before the app is ready mean the user's latest
intent. Replaying both would stack screens. Dropped taps are logged.
