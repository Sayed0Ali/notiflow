/** The registration body the notiflow app sends (`DeviceRegistration.toJson()`). */
export interface DeviceRegistration {
  installationId: string;
  platform: 'android' | 'ios';
  locale: string;
  timezone: string;
  discreet: boolean;
  pushEnabled: boolean;
  appVersion: string | null;
}

/** What to do in your database, in one transaction. */
export interface RegistrationPlan {
  /** Upsert this row, keyed on `installationId`. */
  upsert: DeviceRegistration;
  /** Delete rows with these Installation IDs (the phone got a new one). */
  deleteInstallationIds: string[];
  /** Delete rows with these FCM tokens (the phone moved off tokens). */
  deleteTokens: string[];
}

/** The body isn't a valid registration. Answer 400. */
export class RegistrationError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'RegistrationError';
  }
}

/**
 * Validates a registration request and says what to write. Doing the
 * deletes and the upsert together keeps one row per phone, so nobody is
 * notified twice:
 *
 * ```ts
 * const plan = planRegistration(req.body);
 * await db.transaction(async (tx) => {
 *   await tx.devices.deleteByInstallationIds(plan.deleteInstallationIds);
 *   await tx.devices.deleteByTokens(plan.deleteTokens);
 *   await tx.devices.upsert({ ...plan.upsert, userId, lastSeenAt: new Date() });
 * });
 * ```
 */
export function planRegistration(body: unknown): RegistrationPlan {
  if (typeof body !== 'object' || body === null || Array.isArray(body)) {
    throw new RegistrationError('the body must be a JSON object');
  }
  const json = body as Record<string, unknown>;
  const text = (key: string, max = 256): string => {
    const value = json[key];
    if (typeof value !== 'string' || value.length === 0 || value.length > max) {
      throw new RegistrationError(`${key} must be a non-empty string`);
    }
    return value;
  };
  const flag = (key: string): boolean => {
    const value = json[key];
    if (typeof value !== 'boolean') throw new RegistrationError(`${key} must be a boolean`);
    return value;
  };
  const optional = (key: string): string | null => {
    const value = json[key];
    if (value === undefined || value === null) return null;
    if (typeof value !== 'string' || value.length > 256) {
      throw new RegistrationError(`${key} must be a string`);
    }
    return value;
  };

  const platform = text('platform');
  if (platform !== 'android' && platform !== 'ios') {
    throw new RegistrationError('platform must be android or ios');
  }
  const upsert: DeviceRegistration = {
    installationId: text('installationId'),
    platform,
    locale: text('locale', 35),
    timezone: text('timezone', 64),
    discreet: flag('discreet'),
    pushEnabled: flag('pushEnabled'),
    appVersion: optional('appVersion'),
  };
  const previousId = optional('replacesInstallationId');
  const previousToken = optional('replacesToken');
  return {
    upsert,
    deleteInstallationIds:
      previousId !== null && previousId !== upsert.installationId ? [previousId] : [],
    deleteTokens: previousToken !== null ? [previousToken] : [],
  };
}
