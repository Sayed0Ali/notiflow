/// Every key the kit stores, in one place (all under `notification_kit.`).
abstract final class StorageKeys {
  /// Ids of handled messages (de-dup).
  static const String seen = 'notification_kit.seen';

  /// Keys of routed push taps.
  static const String routed = 'notification_kit.routed';

  /// Subscribed topics.
  static const String topics = 'notification_kit.topics';

  /// The last installation id, to notice a change.
  static const String lastInstallationId = 'notification_kit.last_fid';

  /// Settings the background isolate needs.
  static const String backgroundSettings = 'notification_kit.background';

  /// Buttons tapped without opening the app, waiting for the app.
  static const String backgroundActions = 'notification_kit.bg_actions';
}
