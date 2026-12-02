# Migrating from FCM tokens to Firebase Installation IDs

An existing Flutter app registers devices with `getToken()` and its server
sends with `token:`. This guide moves the app and its server to
Installation IDs (FIDs) without losing devices and without notifying
anyone twice.

## What changed

| Where | Before | Now |
| --- | --- | --- |
| `firebase_messaging` 17 | `getToken()`, `onTokenRefresh`, `deleteToken()` | `register()`, `onRegistered`, `unregister()` (the old calls are deprecated) |
| Android / iOS config | nothing | FID mode on: `firebase_messaging_installation_id_enabled` (manifest), `FirebaseMessagingInstallationIdEnabled` (Info.plist) |
| firebase-admin (Node ≥ 14.1) | `{ token }`, `TokenMessage` | `{ fid }`, `FidMessage`, `{ fids }` for multicast (`token` is deprecated) |
| Dead device error | `messaging/registration-token-not-registered` | `messaging/installation-id-not-registered` |

There is no removal date yet. The FlutterFire PR that removes the token
API ([firebase/flutterfire#18780](https://github.com/firebase/flutterfire/pull/18780))
is held for the next breaking release. Tokens still work today, so you can
migrate in steps.

Three facts shape the plan:

1. **On Android the two modes are exclusive.** Once FID mode is on, the
   app can't read its old token any more (see
   [ADR 0001](adr/0001-register-by-installation-id.md)).
2. **A token isn't an FID.** The server can't turn one into the other, so
   it can't tell that a new FID row and an old token row belong to the
   same phone unless the app says so.
3. **The dead device error code changed.** Cleanup that checks only the
   token code deletes nothing for FID sends. This was confirmed in the
   firebase-admin 14.5.1 source: an `UNREGISTERED` reply to a message with
   `fid` is mapped to `installation-id-not-registered`.

## The order: server first

### Step 1: the server accepts both kinds of row

- Add an `installation_id` column next to `token`. A row has one or the
  other.
- Make the registration endpoint an upsert keyed on `installationId` that
  also accepts the two optional fields notiflow sends:
  - `replacesToken`: delete the row with this token.
  - `replacesInstallationId`: delete the row with this FID. FCM gave the
    phone a new ID.

  Do the deletes and the upsert in one transaction.
- Send each message to whichever target the row has: `{ fid }` or
  `{ token }`. A message takes exactly one target.
- Treat both `messaging/installation-id-not-registered` and
  `messaging/registration-token-not-registered` as "delete this row". Don't
  delete on `invalid-argument`, rate limits or server errors.

Deploy this before any app release in the next step. Old app versions keep
working unchanged.

### Step 2: make sure the app knows its old token

Because of fact 1, only a token **the app stored itself** can be sent as
`replacesToken`.

- If your current release already saves its token locally (many do, to
  avoid re-sending it), you're ready.
- If it doesn't, ship one small release, still in token mode, that saves
  `await FirebaseMessaging.instance.getToken()` to `SharedPreferences`.
  Users who skip it fall back to the cleanup in step 4.

### Step 3: the app moves to notiflow (FID mode)

1. Turn on FID mode and turn off auto-init (see
   [Android setup](guide.md#android-setup) and
   [iOS setup](guide.md#ios-setup)).
2. Remove your `getToken` / `onTokenRefresh` code.
3. Pass the stored token to `init`:

   ```dart
   final prefs = await SharedPreferences.getInstance();
   await Notiflow.instance.init(
     config: config,
     router: router,
     registrar: MyRegistrar(),
     legacyToken: prefs.getString('fcm_token'), // your old key
   );
   ```

notiflow sends the token as `replacesToken` with the first registration and
keeps sending it until your backend returns `RegistrarOk` once. After that
it never sends it again, even if you keep passing it on every launch. Your
server deletes the token row in the same transaction, so the phone ends up
with exactly one row.

notiflow also handles the iOS ordering for you: `register()` is only called
after `getAPNSToken()` returns a token.

### Step 4: clean up

- Some phones never send `replacesToken`, because they skipped step 2.
  For those, nothing refreshes the token row after the upgrade, so expire
  rows not seen for about 60 days. notiflow re-sends its registration at
  least every 7 days, so live FID rows stay fresh. It is **not confirmed**
  whether turning on FID mode makes the old token stop delivering. Until
  the row expires, those phones may get notification messages twice. If
  FCM does reject the token, your cleanup removes the row sooner via
  `registration-token-not-registered`.
- Once no supported app version uses tokens, drop the `token` column and
  the `{ token }` send path.

## While both kinds of row exist

A phone that has both a token row and an FID row can get the same push
twice.

- **Data-only messages that notiflow displays** are de-duplicated on the
  phone by the payload `id`, so the user sees one. Keep `id` the same in
  both sends.
- **Notification messages** (with a `notification` block) are drawn by the
  OS before any app code runs, so the phone can't de-duplicate them.
  `replacesToken` is what prevents those duplicates.

## Checklist

- [ ] Server: `installation_id` column, upsert keyed on it, and
      `replacesToken` / `replacesInstallationId` handled in one transaction.
- [ ] Server: sends `{ fid }` or `{ token }` per row, from firebase-admin ≥ 14.1.
- [ ] Server: deletes rows on both "not registered" codes.
- [ ] App: the old token is stored locally and passed as `legacyToken`.
- [ ] App: FID mode on in the merged Android manifest and in Info.plist.
- [ ] Device test: after upgrading, one phone has one row and gets each
      message once, on Android and on a real iPhone.
