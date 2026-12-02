# ADR 0011: The server package doesn't own a database

**Status:** accepted

**Context.** The payload schema, privacy rules and the move from tokens to
Installation IDs all need matching server code. That code lived as
snippets in the guide, which every team re-typed, and one of them was
wrong: it checked only the token's dead-device code.

**Decision.** `notiflow-server` (Node/TypeScript, npm) provides pure
functions:

- `buildMessage`
- `sendToDevices`, which takes a duck-typed `sendEach`
- `planRegistration`, which returns the rows to upsert and delete

It never touches storage. Teams keep their ORM and schema. The package
tells them what to write, in one transaction. JSON Schemas for the
payload and the registration body are the shared contract with the Dart
side.

**Consequences.** Dart and Node stay in sync only through the schemas and
tests. A schema change must update both. It works with any database and
any framework. firebase-admin is a peer dependency, so its version is the
app's choice (≥ 14.1, for `fid`).
