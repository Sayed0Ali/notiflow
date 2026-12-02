// In-memory stand-ins for the platform plugins, used by notiflow's own
// tests and by NotiflowTester (package:notiflow/testing.dart).
// ignore_for_file: public_member_api_docs

import 'package:notiflow/src/platform/key_value_store.dart';

/// In-memory store; two instances can share [values] to act like two
/// isolates over the same preferences file.
class MemoryKeyValueStore implements KeyValueStore {
  MemoryKeyValueStore([Map<String, Object>? values]) : values = values ?? {};

  final Map<String, Object> values;

  @override
  Future<List<String>?> getStringList(String key) async =>
      (values[key] as List<String>?)?.toList();

  @override
  Future<void> setStringList(String key, List<String> value) async =>
      values[key] = List<String>.of(value);

  @override
  Future<String?> getString(String key) async => values[key] as String?;

  @override
  Future<void> setString(String key, String value) async => values[key] = value;

  @override
  Future<void> remove(String key) async => values.remove(key);

  @override
  Future<void> reload() async {}
}
