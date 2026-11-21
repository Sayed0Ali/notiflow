/// The key of [table] that covers [type]: the exact key first, then the
/// longest dotted prefix (`message` covers `message.new`), else null.
String? matchingTypeKey(Map<String, Object?> table, String type) {
  var key = type;
  while (true) {
    if (table.containsKey(key)) return key;
    final dot = key.lastIndexOf('.');
    if (dot <= 0) return null;
    key = key.substring(0, dot);
  }
}

/// The value for [type] in [table], matched as in `matchingTypeKey`.
V? lookupByType<V>(Map<String, V> table, String type) {
  final key = matchingTypeKey(table, type);
  return key == null ? null : table[key];
}
