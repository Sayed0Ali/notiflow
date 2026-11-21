/// Small persistent storage the kit keeps its state in.
///
/// It must be readable from the background isolate too, so values that
/// another isolate wrote become visible after `reload`.
abstract interface class KeyValueStore {
  /// The list stored under [key], or null.
  Future<List<String>?> getStringList(String key);

  /// Stores [value] under [key].
  Future<void> setStringList(String key, List<String> value);

  /// The string stored under [key], or null.
  Future<String?> getString(String key);

  /// Stores [value] under [key].
  Future<void> setString(String key, String value);

  /// Removes [key].
  Future<void> remove(String key);

  /// Re-reads values another isolate may have written.
  Future<void> reload();
}
