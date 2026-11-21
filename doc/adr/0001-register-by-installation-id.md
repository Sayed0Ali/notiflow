# ADR 0001: Register by Firebase Installation ID

**Status:** accepted

**Context.** firebase_messaging 17 deprecates `getToken`, `onTokenRefresh`
and `deleteToken`. The Admin SDKs deprecate the `token` send target in
favour of `fid`. New apps have no stored tokens to migrate.

**Decision.** Turn FID mode on: `firebase_messaging_installation_id_enabled`
in the Android manifest, `FirebaseMessagingInstallationIdEnabled` in
Info.plist. Use `register()` and `onRegistered`. The backend stores
`installationId` and sends with `fid` (firebase-admin ≥ 14.1). Auto-init is
off (`firebase_messaging_auto_init_enabled=false`,
`FirebaseMessagingAutoInitEnabled=NO`), so nothing registers before the user
grants permission.

**Consequences.** No migration later. On Android, the token API can't be
used once FID mode is on, because the two modes are exclusive. The FID path
is newer and less documented, so each app should check it on a device.
