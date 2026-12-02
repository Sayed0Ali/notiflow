/// Every key the kit stores, in one place (all under `notiflow.`).
abstract final class StorageKeys {
  /// Ids of handled messages (de-dup).
  static const String seen = 'notiflow.seen';

  /// Keys of routed push taps.
  static const String routed = 'notiflow.routed';

  /// Subscribed topics.
  static const String topics = 'notiflow.topics';

  /// The last installation id, to notice a change.
  static const String lastInstallationId = 'notiflow.last_fid';

  /// Settings the background isolate needs.
  static const String backgroundSettings = 'notiflow.background';

  /// Buttons tapped without opening the app, waiting for the app.
  static const String backgroundActions = 'notiflow.bg_actions';

  /// Raw callback handle of the app's background action handler.
  static const String backgroundHandler = 'notiflow.bg_handler';
}
