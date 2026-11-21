import 'package:meta/meta.dart';
import 'package:notification_kit/src/config/foreground_policy.dart';
import 'package:notification_kit/src/config/type_lookup.dart';
import 'package:notification_kit/src/payload/notification_payload.dart';

/// How much a channel may interrupt.
enum KitImportance {
  /// No sound or heads-up.
  low,

  /// Sound, no heads-up.
  normal,

  /// Sound and heads-up.
  high,
}

/// An Android notification channel (a category on iOS has no settings
/// screen, so only Android uses these).
@immutable
class KitChannel {
  /// Creates a channel. [name] and [description] show in system settings,
  /// so pass them localized.
  const KitChannel({
    required this.id,
    required this.name,
    this.description,
    this.importance = KitImportance.normal,
  });

  /// Stable id, shared with the server (`android.notification.channel_id`).
  final String id;

  /// Name shown in system settings.
  final String name;

  /// Description shown in system settings.
  final String? description;

  /// Default urgency of the channel.
  final KitImportance importance;
}

/// What a private notification shows on the lock screen.
@immutable
class PrivacyDefaults {
  /// Creates the defaults. The texts are keyed by language code.
  const PrivacyDefaults({
    required this.genericTitle,
    required this.genericBody,
    this.level = PrivacyLevel.private,
  });

  /// Privacy of messages that don't name one.
  final PrivacyLevel level;

  /// Lock-screen title per language, e.g. `{'ar': 'سواء', 'en': 'SWAA'}`.
  final Map<String, String> genericTitle;

  /// Lock-screen body per language.
  final Map<String, String> genericBody;

  /// The generic title for [locale] (`ar`, `ar-EG`, …).
  String titleFor(String locale) => _pick(genericTitle, locale);

  /// The generic body for [locale].
  String bodyFor(String locale) => _pick(genericBody, locale);

  static String _pick(Map<String, String> texts, String locale) =>
      texts[locale] ??
      texts[locale.split(RegExp('[-_]')).first] ??
      (texts.isEmpty ? '' : texts.values.first);
}

/// Everything the kit needs to know about the app.
///
/// It throws `ArgumentError` when channels don't add up, so a mistake
/// shows on the first run instead of as a missing notification.
class NotificationConfig {
  /// Creates the configuration.
  NotificationConfig({
    required List<KitChannel> channels,
    required this.defaultChannelId,
    required this.privacy,
    Map<String, String> channelByType = const {},
    this.foreground = const ForegroundPolicy(),
    this.androidSmallIcon = 'ic_stat_notify',
  }) : channels = List.unmodifiable(channels),
       channelByType = Map.unmodifiable(channelByType) {
    final ids = <String>{};
    for (final channel in this.channels) {
      if (!ids.add(channel.id)) {
        throw ArgumentError.value(channel.id, 'channels', 'duplicate id');
      }
    }
    if (!ids.contains(defaultChannelId)) {
      throw ArgumentError.value(
        defaultChannelId,
        'defaultChannelId',
        'not one of the channels',
      );
    }
    for (final entry in this.channelByType.entries) {
      if (!ids.contains(entry.value)) {
        throw ArgumentError.value(
          entry.value,
          'channelByType[${entry.key}]',
          'not one of the channels',
        );
      }
    }
  }

  /// The app's channels.
  final List<KitChannel> channels;

  /// Channel for messages that name none (or an unknown one).
  final String defaultChannelId;

  /// Channel per message type or type prefix.
  final Map<String, String> channelByType;

  /// What happens to messages while the app is open.
  final ForegroundPolicy foreground;

  /// Lock-screen privacy.
  final PrivacyDefaults privacy;

  /// Android drawable for the status bar (white on transparent).
  final String androidSmallIcon;

  /// The channel [payload] goes to: the one it names, else the one for
  /// its type, else the default.
  KitChannel channelFor(NotificationPayload payload) =>
      _channel(payload.channelId) ??
      _channel(lookupByType(channelByType, payload.type)) ??
      _channel(defaultChannelId)!;

  KitChannel? _channel(String? id) {
    if (id == null) return null;
    for (final channel in channels) {
      if (channel.id == id) return channel;
    }
    return null;
  }
}
