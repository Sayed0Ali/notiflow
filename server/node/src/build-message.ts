import type { Message } from 'firebase-admin/messaging';
import type {
  BuildOptions,
  DeviceRow,
  Localized,
  NotificationInput,
} from './types.ts';

/** FCM's limit for a message's payload. */
export const MAX_PAYLOAD_BYTES = 4096;

/** The message would exceed FCM's 4 KB payload limit. */
export class PayloadTooLargeError extends Error {
  readonly bytes: number;

  constructor(bytes: number) {
    super(`notiflow: message is ${bytes} bytes, over FCM's ${MAX_PAYLOAD_BYTES}`);
    this.name = 'PayloadTooLargeError';
    this.bytes = bytes;
  }
}

/** Picks the text for [locale]: exact, then language, then fallback. */
export function pickText(
  text: Localized | undefined,
  locale: string | undefined,
  fallbackLocale = 'en',
): string | undefined {
  if (text === undefined || typeof text === 'string') return text;
  const language = locale?.split(/[-_]/)[0];
  return (
    (locale !== undefined ? text[locale] : undefined) ??
    (language !== undefined ? text[language] : undefined) ??
    text[fallbackLocale] ??
    Object.values(text)[0]
  );
}

/**
 * Builds the FCM message for one device, following notiflow's payload
 * schema v1:
 *
 * - Sends to the device's Installation ID (`fid`), or its legacy token.
 * - Picks the text in the device's language. On a discreet device a
 *   private message gets the generic text, since the OS may draw it on the
 *   lock screen before any app code runs. A secret message is data only.
 * - A chat message (`conversation`) is data-only on Android, so the app
 *   draws one conversation notification; iOS gets an alert in the
 *   conversation's thread.
 */
export function buildMessage(
  device: DeviceRow,
  n: NotificationInput,
  options: BuildOptions,
): Message {
  const target = targetOf(device);
  const fallback = options.defaultLocale ?? 'en';
  const privacy = n.privacy ?? 'private';
  const hidden = privacy === 'secret';
  const generic = device.discreet === true && privacy === 'private';
  const title = hidden
    ? undefined
    : pickText(generic ? options.generic.title : n.title, device.locale, fallback);
  const body = hidden
    ? undefined
    : pickText(generic ? options.generic.body : n.body, device.locale, fallback);
  const visible = !hidden && (title !== undefined || body !== undefined);
  const chat = n.conversation !== undefined && !generic;
  const high = visible && (n.priority ?? 'high') !== 'low';

  const data: Record<string, string> = { ...n.extras, v: '1', id: n.id, type: n.type };
  const put = (key: string, value: string | undefined) => {
    if (value !== undefined && value !== '') data[key] = value;
  };
  put('route', n.route);
  if (n.params !== undefined && Object.keys(n.params).length > 0) {
    data.params = JSON.stringify(
      Object.fromEntries(Object.entries(n.params).map(([k, v]) => [k, String(v)])),
    );
  }
  put('channel', n.channel);
  put('priority', n.priority);
  put('privacy', privacy);
  put('image', n.image);
  put('group', n.group);
  put('collapse', n.collapse);
  put(
    'expiresAt',
    n.expiresAt === undefined ? undefined : new Date(n.expiresAt).toISOString(),
  );
  if (chat) {
    put('sender', n.sender);
    put('conversation', n.conversation);
    put('conversationTitle', n.conversationTitle);
    // Data-only on Android: the app draws the conversation from these.
    put('title', title);
    put('body', body);
  }

  const ttl = (n.ttlSeconds ?? 24 * 60 * 60) * 1000;
  const thread = chat ? n.conversation : n.group;
  const message: Message = {
    ...target,
    data,
    android: {
      priority: high ? ('high' as const) : ('normal' as const),
      ttl,
      ...(n.collapse !== undefined && { collapseKey: n.collapse }),
      ...(visible &&
        !chat && {
          notification: {
            title,
            body,
            ...(n.channel !== undefined && { channelId: n.channel }),
            visibility: privacy === 'public' ? ('public' as const) : ('private' as const),
            ...(n.collapse !== undefined && { tag: n.collapse }),
            ...(n.image !== undefined && { imageUrl: n.image }),
          },
        }),
    },
    apns: {
      headers: {
        'apns-priority': high ? '10' : '5',
        'apns-push-type': visible ? 'alert' : 'background',
        ...(n.collapse !== undefined && { 'apns-collapse-id': n.collapse }),
      },
      payload: {
        aps: visible
          ? {
              alert: { ...(title !== undefined && { title }), ...(body !== undefined && { body }) },
              sound: 'default',
              ...(thread !== undefined && { threadId: thread }),
              ...(n.category !== undefined && { category: n.category }),
              ...(n.badge !== undefined && { badge: n.badge }),
              ...(n.image !== undefined && { mutableContent: true }),
            }
          : { contentAvailable: true },
      },
      ...(n.image !== undefined && visible && { fcmOptions: { imageUrl: n.image } }),
    },
  };

  const bytes = Buffer.byteLength(JSON.stringify({ data, alert: { title, body } }));
  if (bytes > MAX_PAYLOAD_BYTES) throw new PayloadTooLargeError(bytes);
  return message;
}

function targetOf(device: DeviceRow): { fid: string } | { token: string } {
  if (device.installationId) return { fid: device.installationId };
  if (device.token) return { token: device.token };
  throw new Error('notiflow: the device has neither an installationId nor a token');
}
