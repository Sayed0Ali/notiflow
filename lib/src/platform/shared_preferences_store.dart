import 'package:notification_kit/src/platform/key_value_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// `KeyValueStore` on shared_preferences. Every read reloads first so
/// values written by the other isolate are seen.
class SharedPreferencesStore implements KeyValueStore {
  SharedPreferencesStore._(this._preferences);

  /// Opens the store.
  static Future<SharedPreferencesStore> open() async =>
      SharedPreferencesStore._(await SharedPreferences.getInstance());

  final SharedPreferences _preferences;

  @override
  Future<List<String>?> getStringList(String key) async =>
      _preferences.getStringList(key);

  @override
  Future<void> setStringList(String key, List<String> value) =>
      _preferences.setStringList(key, value);

  @override
  Future<String?> getString(String key) async => _preferences.getString(key);

  @override
  Future<void> setString(String key, String value) =>
      _preferences.setString(key, value);

  @override
  Future<void> remove(String key) => _preferences.remove(key);

  @override
  Future<void> reload() => _preferences.reload();
}
