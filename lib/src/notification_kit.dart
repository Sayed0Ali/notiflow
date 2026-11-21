/// The single entry point of the package.
///
/// Filled milestone by milestone: `init`, permission, taps, registration
/// and reminders arrive in later versions (see CHANGELOG.md).
class NotificationKit {
  NotificationKit._();

  /// The one instance for the app (plugins are process-wide singletons).
  static final NotificationKit instance = NotificationKit._();
}
