import assert from 'node:assert/strict';
import { describe, test } from 'node:test';
import type { BatchResponse, Message } from 'firebase-admin/messaging';
import {
  buildMessage,
  PayloadTooLargeError,
  pickText,
  planRegistration,
  RegistrationError,
  sendToDevices,
} from '../src/index.ts';

const options = {
  generic: { title: { en: 'MyApp', ar: 'تطبيقي' }, body: { en: 'New notification', ar: 'إشعار جديد' } },
};

const booking = {
  id: 'm1',
  type: 'booking.confirmed',
  title: { en: 'Booking confirmed', ar: 'تم تأكيد الحجز' },
  body: { en: 'Tap to view', ar: 'اضغط للعرض' },
  route: '/bookings/42',
  params: { bookingId: 42 },
  channel: 'bookings',
};

// The built message as plain JSON, to read without the union types.
const json = (m: Message) => JSON.parse(JSON.stringify(m)) as Record<string, any>;

describe('pickText', () => {
  test('exact locale, then language, then fallback, then any', () => {
    const text = { en: 'Hi', ar: 'أهلاً', 'ar-EG': 'إزيك' };
    assert.equal(pickText(text, 'ar-EG'), 'إزيك');
    assert.equal(pickText(text, 'ar-SA'), 'أهلاً');
    assert.equal(pickText(text, 'fr'), 'Hi');
    assert.equal(pickText({ de: 'Hallo' }, 'fr'), 'Hallo');
    assert.equal(pickText('plain', 'ar'), 'plain');
  });
});

describe('buildMessage', () => {
  test('sends to the Installation ID, in the device language, schema v1', () => {
    const m = json(buildMessage({ installationId: 'fid-1', locale: 'ar' }, booking, options));
    assert.equal(m.fid, 'fid-1');
    assert.equal(m.token, undefined);
    assert.equal(m.android.notification.title, 'تم تأكيد الحجز');
    assert.equal(m.apns.payload.aps.alert.body, 'اضغط للعرض');
    assert.deepEqual(m.data, {
      v: '1',
      id: 'm1',
      type: 'booking.confirmed',
      route: '/bookings/42',
      params: '{"bookingId":"42"}',
      channel: 'bookings',
      privacy: 'private',
    });
    assert.equal(m.android.priority, 'high');
    assert.equal(m.android.notification.channelId, 'bookings');
    assert.equal(m.android.notification.visibility, 'private');
  });

  test('a legacy row is sent to its token', () => {
    const m = json(buildMessage({ token: 'tok' }, booking, options));
    assert.equal(m.token, 'tok');
    assert.equal(m.fid, undefined);
  });

  test('a row with no target is an error', () => {
    assert.throws(() => buildMessage({}, booking, options), /neither/);
  });

  test('discreet devices get the generic text for private messages', () => {
    const m = json(buildMessage({ installationId: 'f', discreet: true, locale: 'ar' }, booking, options));
    assert.equal(m.android.notification.title, 'تطبيقي');
    assert.equal(m.apns.payload.aps.alert.body, 'إشعار جديد');
    const pub = json(
      buildMessage({ installationId: 'f', discreet: true }, { ...booking, privacy: 'public' }, options),
    );
    assert.equal(pub.android.notification.title, 'Booking confirmed');
  });

  test('a secret message is data only and silent', () => {
    const m = json(buildMessage({ installationId: 'f' }, { ...booking, privacy: 'secret' }, options));
    assert.equal(m.android.notification, undefined);
    assert.equal(m.android.priority, 'normal');
    assert.equal(m.apns.payload.aps['content-available'] ?? m.apns.payload.aps.contentAvailable, true);
    assert.equal(m.apns.headers['apns-push-type'], 'background');
  });

  test('a chat is data-only on Android and threaded on iOS', () => {
    const m = json(
      buildMessage(
        { installationId: 'f' },
        {
          id: 'c1',
          type: 'chat.message',
          title: 'Mona',
          body: 'Hi',
          sender: 'Mona',
          conversation: 'team',
          conversationTitle: 'Team',
          privacy: 'public',
        },
        options,
      ),
    );
    assert.equal(m.android.notification, undefined);
    assert.equal(m.android.priority, 'high');
    assert.equal(m.data.conversation, 'team');
    assert.equal(m.data.sender, 'Mona');
    assert.equal(m.data.body, 'Hi');
    assert.equal(m.apns.payload.aps.threadId, 'team');
  });

  test('images, collapse, badge and category reach both platforms', () => {
    const m = json(
      buildMessage(
        { installationId: 'f' },
        { ...booking, image: 'https://x/y.jpg', collapse: 'b42', badge: 3, category: 'booking' },
        options,
      ),
    );
    assert.equal(m.android.collapseKey, 'b42');
    assert.equal(m.android.notification.tag, 'b42');
    assert.equal(m.android.notification.imageUrl, 'https://x/y.jpg');
    assert.equal(m.apns.headers['apns-collapse-id'], 'b42');
    assert.equal(m.apns.payload.aps.mutableContent, true);
    assert.equal(m.apns.payload.aps.badge, 3);
    assert.equal(m.apns.payload.aps.category, 'booking');
    assert.equal(m.apns.fcmOptions.imageUrl, 'https://x/y.jpg');
  });

  test('over 4 KB is refused', () => {
    assert.throws(
      () => buildMessage({ installationId: 'f' }, { ...booking, body: 'x'.repeat(5000) }, options),
      PayloadTooLargeError,
    );
  });
});

describe('sendToDevices', () => {
  const response = (code?: string) =>
    code === undefined
      ? { success: true, messageId: 'ok' }
      : { success: false, error: { code, message: code } };

  test('batches by 500 and collects dead devices by their target', async () => {
    const calls: number[] = [];
    const messaging = {
      async sendEach(messages: Message[]): Promise<BatchResponse> {
        calls.push(messages.length);
        const responses = messages.map((m) => {
          const target = m as { fid?: string; token?: string };
          if (target.fid === 'dead-fid') return response('messaging/installation-id-not-registered');
          if (target.token === 'dead-token') return response('messaging/registration-token-not-registered');
          if (target.fid === 'busy') return response('messaging/message-rate-exceeded');
          return response();
        });
        return {
          responses,
          successCount: responses.filter((r) => r.success).length,
          failureCount: responses.filter((r) => !r.success).length,
        } as BatchResponse;
      },
    };
    const devices = [
      ...Array.from({ length: 600 }, (_, i) => ({ installationId: `fid-${i}` })),
      { installationId: 'dead-fid' },
      { token: 'dead-token' },
      { installationId: 'busy' },
      { installationId: 'skip-me' },
      {},
    ];
    const report = await sendToDevices(
      messaging,
      devices,
      (d) => (d.installationId === 'skip-me' ? null : booking),
      options,
    );
    assert.deepEqual(calls, [500, 103]);
    assert.equal(report.sent, 600);
    assert.equal(report.skipped, 1);
    assert.equal(report.failed, 4);
    assert.deepEqual(report.dead, { installationIds: ['dead-fid'], tokens: ['dead-token'] });
    assert.deepEqual(
      report.errors.map((e) => e.code).sort(),
      [
        'messaging/installation-id-not-registered',
        'messaging/message-rate-exceeded',
        'messaging/registration-token-not-registered',
        'notiflow/build-failed',
      ],
    );
  });
});

describe('planRegistration', () => {
  const body = {
    installationId: 'fid-2',
    platform: 'android',
    locale: 'ar',
    timezone: 'Africa/Cairo',
    discreet: true,
    pushEnabled: true,
    appVersion: '1.4.0',
  };

  test('a plain registration is an upsert', () => {
    const plan = planRegistration(body);
    assert.deepEqual(plan.upsert, body);
    assert.deepEqual(plan.deleteInstallationIds, []);
    assert.deepEqual(plan.deleteTokens, []);
  });

  test('replaced IDs and tokens are deleted in the same plan', () => {
    const plan = planRegistration({ ...body, replacesInstallationId: 'fid-1', replacesToken: 'tok' });
    assert.deepEqual(plan.deleteInstallationIds, ['fid-1']);
    assert.deepEqual(plan.deleteTokens, ['tok']);
    assert.equal('replacesToken' in plan.upsert, false);
  });

  test('invalid bodies are refused', () => {
    assert.throws(() => planRegistration(null), RegistrationError);
    assert.throws(() => planRegistration({ ...body, platform: 'web' }), /platform/);
    assert.throws(() => planRegistration({ ...body, discreet: 'yes' }), /discreet/);
    assert.throws(() => planRegistration({ ...body, installationId: '' }), /installationId/);
  });
});
