/** Text in one language, or per language code (`{ en: 'Hi', ar: 'أهلاً' }`). */
export type Localized = string | Readonly<Record<string, string>>;

/**
 * A device row as your backend stores it. A row has an Installation ID
 * (from the notiflow app) or, while old app versions are still around, an
 * FCM token.
 */
export interface DeviceRow {
  /** Firebase Installation ID: the `fid` send target. */
  readonly installationId?: string | null;
  /** Legacy FCM registration token (old app versions). */
  readonly token?: string | null;
  /** `android` or `ios`, as the app registered it. */
  readonly platform?: 'android' | 'ios' | string;
  /** Language the app runs in (`ar`, `en-GB`). Picks the text. */
  readonly locale?: string;
  /** Discreet mode: private messages get the generic text. */
  readonly discreet?: boolean;
}

/** Who may read a notification's text. */
export type Privacy = 'public' | 'private' | 'secret';

/** One notification, before it is rendered for a device. */
export interface NotificationInput {
  /** Unique message id (a UUID): notiflow shows and routes it once. */
  readonly id: string;
  /** Dot-separated kind (`booking.updated`): picks channel, policy, buttons. */
  readonly type: string;
  readonly title?: Localized;
  readonly body?: Localized;
  /** Deep link the app opens on tap (`/bookings/42`). */
  readonly route?: string;
  /** Values for the route or screen. */
  readonly params?: Readonly<Record<string, string | number | boolean>>;
  /** Android channel id (one of the app's channels). */
  readonly channel?: string;
  /** `high` (default) shows heads-up; `low` is quiet. */
  readonly priority?: 'high' | 'normal' | 'low';
  /** Defaults to `private`. `secret` is never displayed. */
  readonly privacy?: Privacy;
  /** https URL of an image (≤ 1 MB). */
  readonly image?: string;
  /** Android group / iOS thread. */
  readonly group?: string;
  /** A newer message with the same key replaces the older one. */
  readonly collapse?: string;
  /** After this moment the app drops the message. */
  readonly expiresAt?: Date | string;
  /** Chat: who wrote it. */
  readonly sender?: string;
  /** Chat: messages of one conversation share one notification. */
  readonly conversation?: string;
  /** Chat: name of a group conversation. */
  readonly conversationTitle?: string;
  /** iOS category: the app's `actionsByType` key, for buttons. */
  readonly category?: string;
  /** iOS badge number. */
  readonly badge?: number;
  /** How long FCM keeps trying, in seconds. Default: one day. */
  readonly ttlSeconds?: number;
  /** Extra string values for the app (`payload.extras`). */
  readonly extras?: Readonly<Record<string, string>>;
}

/** Options shared by every message you build. */
export interface BuildOptions {
  /** Text shown instead of private messages on discreet devices. */
  readonly generic: { readonly title: Localized; readonly body: Localized };
  /** Language used when the device's isn't available. Default `en`. */
  readonly defaultLocale?: string;
}
