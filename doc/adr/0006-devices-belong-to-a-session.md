# ADR 0006: Push devices belong to a session

**Status:** accepted (backend contract)

**Decision.** The backend stores each device row with the session (refresh
token family) that registered it, with cascade delete. The registration
endpoint takes the session from the access token. The upsert is keyed on
`installationId` and moves the row to the caller's user and session. In
the same transaction, it deletes the rows named by
`replacesInstallationId` (the phone's previous FID) and `replacesToken`
(its FCM token from before the move to FIDs). One phone then has one row.

**Consequences.**

- Logout, logout-all, password reset and session revocation stop pushes
  with no extra client call, even if the phone is offline.
- On the client, `detachUser` drops pending registrations and queues an
  `unregister` as a second line of defence. It doesn't call FCM, so topics
  keep working for guests.
