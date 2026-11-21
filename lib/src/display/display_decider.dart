import 'package:meta/meta.dart';
import 'package:notification_kit/src/config/foreground_policy.dart';
import 'package:notification_kit/src/config/notification_config.dart';
import 'package:notification_kit/src/display/local_id.dart';
import 'package:notification_kit/src/payload/notification_payload.dart';

/// Why a message was not handed on.
enum DropReason {
  /// The same message id was handled before.
  duplicate,

  /// It arrived after its `expiresAt`.
  expired,

  /// Its data could not identify a message.
  invalid,

  /// Policy or privacy says not to show it, and no app is listening.
  policySilent,
}

/// What to do with one incoming message.
sealed class DisplayDecision {
  const DisplayDecision();
}

/// Show a local notification with this content.
final class ShowNotification extends DisplayDecision {
  /// Creates the decision.
  const ShowNotification({
    required this.payload,
    required this.channel,
    required this.localId,
    required this.title,
    required this.body,
    required this.privacy,
    required this.importance,
    required this.actions,
    this.category,
  });

  /// The message.
  final NotificationPayload payload;

  /// The channel it goes to.
  final KitChannel channel;

  /// Stable notification id derived from the message's display key.
  final int localId;

  /// Title to show: the generic one for private messages in discreet
  /// mode.
  final String title;

  /// Body to show, chosen like [title].
  final String body;

  /// Effective privacy (never secret here). Android shows private
  /// notifications as "contents hidden" on a lock screen set to hide
  /// sensitive content.
  final PrivacyLevel privacy;

  /// Effective urgency.
  final KitImportance importance;

  /// Buttons for this message type.
  final List<KitAction> actions;

  /// iOS category id for the buttons, if any.
  final String? category;
}

/// Hand the message to the app, without a system notification.
final class ForwardToApp extends DisplayDecision {
  /// Creates the decision.
  const ForwardToApp(this.payload, this.mode);

  /// The message.
  final NotificationPayload payload;

  /// `inApp` (the app shows a banner) or `silent`.
  final ForegroundMode mode;
}

/// The operating system already showed it; nothing to do.
final class LeftToSystem extends DisplayDecision {
  /// Creates the decision.
  const LeftToSystem(this.payload);

  /// The message.
  final NotificationPayload payload;
}

/// Ignore the message.
final class Drop extends DisplayDecision {
  /// Creates the decision.
  const Drop(this.reason);

  /// Why.
  final DropReason reason;
}

/// Decides, without side effects, what happens to an incoming message.
@immutable
class DisplayDecider {
  /// Creates a decider for [config].
  const DisplayDecider(this.config);

  /// The app's configuration.
  final NotificationConfig config;

  /// Decides for [payload].
  ///
  /// [inForeground]: the app is open. [shownBySystem]: the OS already
  /// displayed it (a notification message while the app was closed).
  /// [isNew]: its id was not handled before. [discreet]: private
  /// messages get the generic text in [locale] instead of their own.
  DisplayDecision decide(
    NotificationPayload payload, {
    required bool inForeground,
    required bool shownBySystem,
    required bool isNew,
    required bool discreet,
    required DateTime now,
    required String locale,
  }) {
    if (!isNew) return const Drop(DropReason.duplicate);
    if (payload.isExpiredAt(now)) return const Drop(DropReason.expired);
    if (shownBySystem) return LeftToSystem(payload);

    final privacy = payload.privacy ?? config.privacy.level;
    final mode = inForeground
        ? config.foreground.modeFor(payload.type)
        : ForegroundMode.show;
    final canShow =
        mode == ForegroundMode.show &&
        privacy != PrivacyLevel.secret &&
        payload.hasText;
    if (!canShow) {
      if (!inForeground) return const Drop(DropReason.policySilent);
      return ForwardToApp(
        payload,
        mode == ForegroundMode.show ? ForegroundMode.silent : mode,
      );
    }

    final channel = config.channelFor(payload);
    final generic = discreet && privacy == PrivacyLevel.private;
    return ShowNotification(
      payload: payload,
      channel: channel,
      localId: localNotificationId(payload.displayKey),
      title: generic ? config.privacy.titleFor(locale) : payload.title ?? '',
      body: generic ? config.privacy.bodyFor(locale) : payload.body ?? '',
      privacy: privacy,
      importance: _importance(payload.priority) ?? channel.importance,
      actions: config.actionsFor(payload.type),
      category: config.categoryFor(payload.type),
    );
  }

  static KitImportance? _importance(NotificationPriority? priority) =>
      switch (priority) {
        null => null,
        NotificationPriority.low => KitImportance.low,
        NotificationPriority.normal => KitImportance.normal,
        NotificationPriority.high => KitImportance.high,
      };
}
