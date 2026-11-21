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

/// An Android notification channel.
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

  /// Reads a channel written by `toJson`.
  factory KitChannel.fromJson(Map<String, Object?> json) => KitChannel(
    id: json['id']! as String,
    name: json['name']! as String,
    description: json['description'] as String?,
    importance: KitImportance.values.byName(json['importance']! as String),
  );

  /// Stable id, shared with the server (`android.notification.channel_id`).
  final String id;

  /// Name shown in system settings.
  final String name;

  /// Description shown in system settings.
  final String? description;

  /// Default urgency of the channel.
  final KitImportance importance;

  /// JSON for the background isolate.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'importance': importance.name,
  };
}

/// A button on a notification.
@immutable
class KitAction {
  /// Creates an action. [title] is shown on the button: pass it localized.
  const KitAction({
    required this.id,
    required this.title,
    this.opensApp = false,
    this.destructive = false,
  });

  /// Reads an action written by `toJson`.
  factory KitAction.fromJson(Map<String, Object?> json) => KitAction(
    id: json['id']! as String,
    title: json['title']! as String,
    opensApp: json['opensApp'] == true,
    destructive: json['destructive'] == true,
  );

  /// Id reported back when tapped.
  final String id;

  /// Button text.
  final String title;

  /// Whether tapping opens the app (routed like a tap) or is handled in
  /// the background (reported on `NotificationKit.backgroundActions`).
  final bool opensApp;

  /// Shown as destructive on iOS.
  final bool destructive;

  /// JSON for the background isolate.
  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'opensApp': opensApp,
    'destructive': destructive,
  };
}

/// Lock-screen privacy defaults.
@immutable
class PrivacyDefaults {
  /// Creates the defaults. The texts are keyed by language code.
  const PrivacyDefaults({
    required this.genericTitle,
    required this.genericBody,
    this.level = PrivacyLevel.private,
  });

  /// Reads defaults written by `toJson`.
  factory PrivacyDefaults.fromJson(Map<String, Object?> json) =>
      PrivacyDefaults(
        level: PrivacyLevel.values.byName(json['level']! as String),
        genericTitle: _strings(json['genericTitle']),
        genericBody: _strings(json['genericBody']),
      );

  /// Privacy of messages that don't name one.
  final PrivacyLevel level;

  /// Generic title per language, e.g. `{'ar': 'سواء', 'en': 'SWAA'}`. Used
  /// instead of the real text for private messages in discreet mode.
  final Map<String, String> genericTitle;

  /// Generic body per language.
  final Map<String, String> genericBody;

  /// The generic title for [locale] (`ar`, `ar-EG`, …).
  String titleFor(String locale) => _pick(genericTitle, locale);

  /// The generic body for [locale].
  String bodyFor(String locale) => _pick(genericBody, locale);

  /// JSON for the background isolate.
  Map<String, Object?> toJson() => {
    'level': level.name,
    'genericTitle': genericTitle,
    'genericBody': genericBody,
  };

  static String _pick(Map<String, String> texts, String locale) =>
      texts[locale] ??
      texts[locale.split(RegExp('[-_]')).first] ??
      (texts.isEmpty ? '' : texts.values.first);
}

Map<String, String> _strings(Object? json) => {
  for (final entry in (json! as Map<String, Object?>).entries)
    entry.key: entry.value! as String,
};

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
    Map<String, List<KitAction>> actionsByType = const {},
    this.foreground = const ForegroundPolicy(),
    this.androidSmallIcon = 'ic_stat_notify',
  }) : channels = List.unmodifiable(channels),
       channelByType = Map.unmodifiable(channelByType),
       actionsByType = Map.unmodifiable(actionsByType) {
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

  /// Reads a configuration written by `toJson`.
  factory NotificationConfig.fromJson(Map<String, Object?> json) {
    final foreground = json['foreground']! as Map<String, Object?>;
    final actions = json['actionsByType']! as Map<String, Object?>;
    return NotificationConfig(
      channels: [
        for (final channel in json['channels']! as List<Object?>)
          KitChannel.fromJson(channel! as Map<String, Object?>),
      ],
      defaultChannelId: json['defaultChannelId']! as String,
      privacy: PrivacyDefaults.fromJson(
        json['privacy']! as Map<String, Object?>,
      ),
      channelByType: _strings(json['channelByType']),
      actionsByType: {
        for (final entry in actions.entries)
          entry.key: [
            for (final action in entry.value! as List<Object?>)
              KitAction.fromJson(action! as Map<String, Object?>),
          ],
      },
      foreground: ForegroundPolicy(
        fallback: ForegroundMode.values.byName(
          foreground['fallback']! as String,
        ),
        byType: {
          for (final entry in _strings(foreground['byType']).entries)
            entry.key: ForegroundMode.values.byName(entry.value),
        },
      ),
      androidSmallIcon: json['androidSmallIcon']! as String,
    );
  }

  /// The app's channels.
  final List<KitChannel> channels;

  /// Channel for messages that name none (or an unknown one).
  final String defaultChannelId;

  /// Channel per message type or type prefix.
  final Map<String, String> channelByType;

  /// Buttons per message type or type prefix. The matching key is also
  /// the iOS category id, so the server sends it as `aps.category`.
  final Map<String, List<KitAction>> actionsByType;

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

  /// The iOS category (the matching `actionsByType` key) for [type].
  String? categoryFor(String type) => matchingTypeKey(actionsByType, type);

  /// The buttons for messages of [type].
  List<KitAction> actionsFor(String type) =>
      lookupByType(actionsByType, type) ?? const [];

  /// JSON for the background isolate.
  Map<String, Object?> toJson() => {
    'channels': [for (final channel in channels) channel.toJson()],
    'defaultChannelId': defaultChannelId,
    'channelByType': channelByType,
    'actionsByType': {
      for (final entry in actionsByType.entries)
        entry.key: [for (final action in entry.value) action.toJson()],
    },
    'foreground': {
      'fallback': foreground.fallback.name,
      'byType': {
        for (final entry in foreground.byType.entries)
          entry.key: entry.value.name,
      },
    },
    'privacy': privacy.toJson(),
    'androidSmallIcon': androidSmallIcon,
  };

  KitChannel? _channel(String? id) {
    if (id == null) return null;
    for (final channel in channels) {
      if (channel.id == id) return channel;
    }
    return null;
  }
}
