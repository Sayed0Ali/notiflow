import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Loads the time-zone database and points `tz.local` at the device zone.
abstract interface class TimeZoneGateway {
  /// Makes `tz.local` the device's zone and returns its IANA name.
  Future<String> useDeviceZone();
}

/// `TimeZoneGateway` on flutter_timezone + timezone.
class FlutterTimeZoneGateway implements TimeZoneGateway {
  bool _loaded = false;

  @override
  Future<String> useDeviceZone() async {
    if (!_loaded) {
      tz_data.initializeTimeZones();
      _loaded = true;
    }
    final name = (await FlutterTimezone.getLocalTimezone()).identifier;
    try {
      tz.setLocalLocation(tz.getLocation(name));
    } on tz.LocationNotFoundException {
      tz.setLocalLocation(tz.UTC);
      return 'UTC';
    }
    return name;
  }
}
