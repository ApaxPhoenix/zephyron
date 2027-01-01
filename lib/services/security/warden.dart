import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:zephyron/services/store/database.dart';
import 'package:zephyron/services/security/enums.dart';

class Strike {
  final DateTime at;

  final String who;

  final int weight;

  const Strike({required this.at, required this.who, required this.weight});

  factory Strike.fromJson(Map<String, dynamic> input) {
    return Strike(
      at: DateTime.parse(input['at'] as String),
      who: input['who'] as String? ?? '',
      weight: input['weight'] as int? ?? 1,
    );
  }

  Map<String, dynamic> toJson() => {
    'at': at.toIso8601String(),
    'who': who,
    'weight': weight,
  };
}

class Warden {
  static FlutterSecureStorage storage = Database.keychain;
  static const key = 'warden';

  static const int lockout = 6;
  static const Duration burst = Duration(minutes: 15);
  static const Duration shortest = Duration(minutes: 1);
  static const Duration longest = Duration(hours: 2);

  static const int purge = 24;
  static const Duration window = Duration(hours: 6);

  static const Duration rotation = Duration(minutes: 10);

  static const Duration reflex = Duration(seconds: 2);

  static const double kinship = 0.4;

  static const Duration drift = Duration(minutes: 2);

  static DateTime Function() clock = DateTime.now;

  static Uint8List pepper = fresh();
  static Set<String>? previous;
  static final Map<String, Set<String>> sprayed = {};

  static Uint8List fresh() {
    final source = math.Random.secure();
    return Uint8List.fromList(
      List<int>.generate(32, (_) => source.nextInt(256)),
    );
  }

  static String stamp(String guess) =>
      Hmac(sha256, pepper).convert(utf8.encode(guess)).toString();

  static Future<Map<String, dynamic>> load() async {
    try {
      final raw = await storage.read(key: key);
      if (raw == null || raw.isEmpty) return {};
      return json.decode(raw) as Map<String, dynamic>;
    } catch (error) {
      developer.log(
        'Failed to read device-wide unlock ledger from secure storage',
        name: 'Warden.load',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
      return {};
    }
  }

  static Future<void> save(Map<String, dynamic> state) async {
    try {
      await storage.write(key: key, value: json.encode(state));
    } catch (error) {
      developer.log(
        'Failed to persist device-wide unlock ledger to secure storage',
        name: 'Warden.save',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
    }
  }

  static List<Strike> strikes(Map<String, dynamic> state) {
    return (state['strikes'] as List<dynamic>? ?? const [])
        .map((entry) => Strike.fromJson(entry as Map<String, dynamic>))
        .toList();
  }

  static Future<Duration?> remaining() async {
    final until = (await load())['until'] as String?;
    if (until == null) return null;
    final left = DateTime.parse(until).difference(clock());
    return left.isNegative ? null : left;
  }

  static Future<int> check() async {
    final now = clock();
    return strikes(await load())
        .where((strike) => now.difference(strike.at) <= window)
        .fold<int>(0, (total, strike) => total + strike.weight);
  }

  static Future<Verdict> record(String name, String guess) async {
    final now = clock();
    final state = await load();
    final history = strikes(state);
    final peer = sha256
        .convert(utf8.encode('warden:$name'))
        .toString()
        .substring(0, 16);
    final latest = state['latest'] != null
        ? DateTime.parse(state['latest'] as String)
        : null;
    final last = history.isNotEmpty ? history.last : null;

    final levels = <String>[];
    var weight = 1;

    final mac = Hmac(sha256, pepper);
    final text = guess.trim();
    final shape = text.length < 2
        ? {mac.convert(utf8.encode(text)).toString()}
        : {
            for (var index = 0; index < text.length - 1; index++)
              mac
                  .convert(utf8.encode(text.substring(index, index + 2)))
                  .toString(),
          };
    final merged = previous?.union(shape).length ?? 0;
    final portrait = previous == null || merged == 0
        ? 1.0
        : previous!.intersection(shape).length / merged;
    if (previous != null && portrait < kinship) {
      weight += 1;
      levels.add('unrelated guess');
    } else if (previous == null &&
        last != null &&
        now.difference(last.at).abs() <= rotation) {
      weight += 1;
      levels.add('restarted between attempts');
    }
    previous = shape;

    final targets = sprayed.putIfAbsent(stamp(guess), () => {});
    if (targets.isNotEmpty && !targets.contains(peer)) {
      weight += 3;
      levels.add('same passphrase on another identity');
    }
    targets.add(peer);

    if (last != null &&
        last.who != peer &&
        now.difference(last.at).abs() <= rotation) {
      weight += 1;
      levels.add('switched identity');
    }

    if (last != null &&
        now.difference(last.at) < reflex &&
        !now.isBefore(last.at)) {
      weight += 2;
      levels.add('faster than a person');
    }

    if (latest != null && now.isBefore(latest.subtract(drift))) {
      weight += 8;
      levels.add('clock wound back');
    }

    history.add(Strike(at: now, who: peer, weight: weight));
    final held = history
        .where((strike) => now.difference(strike.at).abs() <= window)
        .toList();
    final score = held.fold<int>(0, (total, strike) => total + strike.weight);

    state['strikes'] = held.map((strike) => strike.toJson()).toList();
    state['latest'] = (latest != null && latest.isAfter(now) ? latest : now)
        .toIso8601String();

    developer.log(
      'Failed unlock weighed $weight (${levels.isEmpty ? 'no signals' : levels.join(', ')}); device suspicion now $score of $purge',
      name: 'Warden.record',
      level: 900,
    );

    if (score >= purge) {
      await save(state);
      return Verdict.purge;
    }

    final recent = held
        .where((strike) => now.difference(strike.at).abs() <= burst)
        .length;
    if (recent >= lockout) {
      final count = (state['lockouts'] as int? ?? 0) + 1;
      var duration = shortest * math.pow(2, count - 1).toInt();
      if (duration > longest) duration = longest;
      state['lockouts'] = count;
      state['until'] = now.add(duration).toIso8601String();
      await save(state);
      developer.log(
        'Locked every identity on this device for ${duration.inSeconds} seconds after $recent failures across identities',
        name: 'Warden.record',
        level: 1000,
      );
      return Verdict.lockout;
    }

    await save(state);
    return Verdict.allow;
  }

  static Future<void> absolve(String name) async {
    final state = await load();
    final peer = sha256
        .convert(utf8.encode('warden:$name'))
        .toString()
        .substring(0, 16);
    final held = strikes(state).where((strike) => strike.who != peer).toList();
    state['strikes'] = held.map((strike) => strike.toJson()).toList();
    if (held.isEmpty) {
      state.remove('lockouts');
      state.remove('until');
    }
    previous = null;
    for (final targets in sprayed.values) {
      targets.remove(peer);
    }
    sprayed.removeWhere((_, targets) => targets.isEmpty);
    await save(state);
  }

  static void erase() {
    previous = null;
    sprayed.clear();
    pepper = fresh();
  }
}
