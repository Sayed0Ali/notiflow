# ADR 0005: Localized on the server, by device locale

**Status:** accepted

**Decision.**

- Each device registration carries `locale`. The app calls
  `updateDevice(locale:)` when its in-app language changes, and the server
  renders text in that locale.
- No `title_loc_key` or `loc-key`.
- Channel names and button titles are passed to the kit already localized.
  On a language change, the app calls `updateConfig`.

**Why.** Loc-keys follow the **system** language, but apps often have their
own language switch. Loc-keys would also duplicate strings into Android
`strings.xml` and iOS `Localizable.strings`.

**RTL.** The OS lays out Arabic text right to left. When an Arabic string
begins with a digit or a Latin word, the server starts it with U+200F
(RLM).
