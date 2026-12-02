# notiflow-server

The server side of [notiflow](https://pub.dev/packages/notiflow), the
Flutter notifications package. It builds FCM messages the app understands,
sends them in batches, tells you which devices are dead, and accepts
device registrations without leaving duplicate rows.

It isn't on npm yet. Until it is, build it from this repository and install
it from the folder:

```sh
git clone https://github.com/Sayed0Ali/notiflow.git
cd notiflow/server/node && npm install && npm run build
# then, in your backend:
npm install /path/to/notiflow/server/node firebase-admin
```

The code has no dependencies besides firebase-admin, so you can also copy
`src/` into your project.

Requires firebase-admin ≥ 14.1 (`fid` targets) and Node 20+.

## What it does for you

| You need | notiflow-server does it |
| --- | --- |
| Messages in each user's language | Picks the text for the device's `locale` (`ar-EG` → `ar` → default). |
| Privacy on the lock screen | Discreet devices get your generic text for private messages, because the OS may draw it before app code runs. `secret` messages are data only. |
| Correct targets | Sends to the Installation ID (`fid`), or to the legacy token for old app versions. |
| Chat notifications | Conversation messages are data-only on Android, so the app draws one notification per chat. iOS gets a threaded alert. |
| Batches and cleanup | Sends 500 per call. Dead devices are reported for both `installation-id-not-registered` and `registration-token-not-registered`. |
| No duplicate devices | `planRegistration` validates the app's body and lists the rows to delete (old Installation ID, old token) in the same transaction. |
| A payload contract | JSON Schemas in `schema/` for the payload and the registration body. |

## Send

```ts
import { getMessaging } from 'firebase-admin/messaging';
import { sendToDevices } from 'notiflow-server';

const report = await sendToDevices(
  getMessaging(),
  devices, // rows: { installationId | token, locale, discreet }
  (device) => ({
    id: crypto.randomUUID(),
    type: 'booking.confirmed',
    title: { en: 'Booking confirmed', ar: 'تم تأكيد الحجز' },
    body: { en: 'Tap to view', ar: 'اضغط للعرض' },
    route: '/bookings/42',
    channel: 'bookings',
  }),
  { generic: { title: 'MyApp', body: { en: 'New notification', ar: 'إشعار جديد' } } },
);

await db.devices.deleteByInstallationIds(report.dead.installationIds);
await db.devices.deleteByTokens(report.dead.tokens);
```

`buildMessage(device, notification, options)` builds a single message if you
send it yourself.

## Register devices

The app's `DeviceRegistrar` sends `DeviceRegistration.toJson()`:

```ts
import { planRegistration, RegistrationError } from 'notiflow-server';

app.put('/devices/:id', async (req, res) => {
  let plan;
  try {
    plan = planRegistration(req.body);
  } catch (e) {
    if (e instanceof RegistrationError) return res.status(400).send(e.message);
    throw e;
  }
  await db.transaction(async (tx) => {
    await tx.devices.deleteByInstallationIds(plan.deleteInstallationIds);
    await tx.devices.deleteByTokens(plan.deleteTokens);
    await tx.devices.upsert({ ...plan.upsert, userId: req.user.id, lastSeenAt: new Date() });
  });
  res.sendStatus(204);
});
```

Expire rows not seen for about 60 days. The app re-registers at least
every 7 days.

## Moving off FCM tokens

Keep both kinds of row while old app versions are installed. Send to
whichever target a row has, and delete the token row when a registration
carries `replacesToken`. See the
[migration guide](https://github.com/Sayed0Ali/notiflow/blob/main/doc/migrating-from-tokens.md).

## License

MIT
