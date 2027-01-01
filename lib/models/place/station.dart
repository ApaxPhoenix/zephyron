import 'package:zephyron/models/place/enums.dart';

class Station {
  final String id;
  final int rssi;
  final int snr;
  final int hops;
  final bool asleep;
  final DateTime seen;

  const Station({
    required this.id,
    required this.rssi,
    required this.snr,
    required this.hops,
    required this.asleep,
    required this.seen,
  });

  Presence get presence {
    final quiet = DateTime.now().difference(seen);
    if (quiet > Duration(minutes: asleep ? 30 : 5)) {
      return Presence.offline;
    }
    return asleep || quiet > const Duration(seconds: 75)
        ? Presence.sleep
        : Presence.online;
  }
}
