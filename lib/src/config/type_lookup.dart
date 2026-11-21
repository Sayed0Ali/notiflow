/// The value for [type] in [table]: the exact key first, then the longest
/// dotted prefix (`message` matches `message.new`), else null.
V? lookupByType<V>(Map<String, V> table, String type) {
  var key = type;
  while (true) {
    final value = table[key];
    if (value != null) return value;
    final dot = key.lastIndexOf('.');
    if (dot <= 0) return null;
    key = key.substring(0, dot);
  }
}
