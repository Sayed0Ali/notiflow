import type { BatchResponse, Message } from 'firebase-admin/messaging';
import { buildMessage } from './build-message.ts';
import type { BuildOptions, DeviceRow, NotificationInput } from './types.ts';

/** The part of firebase-admin's `Messaging` this module uses. */
export interface MessagingLike {
  sendEach(messages: Message[], dryRun?: boolean): Promise<BatchResponse>;
}

/** FCM error codes that mean the device is gone for good. */
export const DEAD_DEVICE_CODES: ReadonlySet<string> = new Set([
  // A `fid` send. Note: not the token code below.
  'messaging/installation-id-not-registered',
  // A `token` send (old app versions).
  'messaging/registration-token-not-registered',
]);

/** What happened to a batch. Delete the `dead` rows. */
export interface SendReport<D extends DeviceRow> {
  sent: number;
  failed: number;
  skipped: number;
  dead: { installationIds: string[]; tokens: string[] };
  errors: { device: D; code: string; message: string }[];
}

/**
 * Renders and sends one notification per device, 500 per `sendEach` call
 * (FCM's limit). [render] returns null to skip a device. A device whose
 * message can't be built (no target, over 4 KB) is reported in `errors`.
 *
 * Dead devices (both "not registered" codes) are collected in `dead`, for
 * you to delete. Other errors (rate limits, server errors, invalid
 * arguments) are only reported: don't delete on those.
 */
export async function sendToDevices<D extends DeviceRow>(
  messaging: MessagingLike,
  devices: readonly D[],
  render: (device: D) => NotificationInput | null,
  options: BuildOptions & { dryRun?: boolean },
): Promise<SendReport<D>> {
  const report: SendReport<D> = {
    sent: 0,
    failed: 0,
    skipped: 0,
    dead: { installationIds: [], tokens: [] },
    errors: [],
  };
  const batch: { device: D; message: Message }[] = [];
  for (const device of devices) {
    const notification = render(device);
    if (notification === null) {
      report.skipped++;
      continue;
    }
    try {
      batch.push({ device, message: buildMessage(device, notification, options) });
    } catch (error) {
      report.failed++;
      report.errors.push({ device, code: 'notiflow/build-failed', message: String(error) });
    }
  }

  for (let i = 0; i < batch.length; i += 500) {
    const chunk = batch.slice(i, i + 500);
    const result = await messaging.sendEach(
      chunk.map((entry) => entry.message),
      options.dryRun,
    );
    result.responses.forEach((response, j) => {
      const entry = chunk[j];
      if (entry === undefined) return;
      if (response.success) {
        report.sent++;
        return;
      }
      report.failed++;
      const code = response.error?.code ?? 'unknown';
      report.errors.push({
        device: entry.device,
        code,
        message: response.error?.message ?? '',
      });
      if (!DEAD_DEVICE_CODES.has(code)) return;
      const message = entry.message as { fid?: string; token?: string };
      if (message.fid !== undefined) report.dead.installationIds.push(message.fid);
      else if (message.token !== undefined) report.dead.tokens.push(message.token);
    });
  }
  return report;
}
