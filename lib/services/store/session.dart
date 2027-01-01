import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite_sqlcipher/sqflite.dart' as cipher;
import 'package:zephyron/services/security/keeper.dart';
import 'package:zephyron/services/security/duress.dart';
import 'package:zephyron/services/security/locker.dart';
import 'package:zephyron/services/security/passkey.dart';
import 'package:zephyron/services/security/warden.dart';
import 'package:zephyron/services/store/database.dart';
import 'package:zephyron/services/store/ledger.dart';
import 'package:zephyron/models/person/identity.dart';
import 'package:zephyron/services/security/enums.dart';

class Quarantined implements Exception {
  final Duration remaining;

  Quarantined(this.remaining);

  @override
  String toString() =>
      'This identity is temporarily quarantined for ${remaining.inSeconds} more seconds after repeated failed unlock attempts.';
}

class Annihilated implements Exception {
  final String name;

  Annihilated(this.name);

  @override
  String toString() =>
      'Identity "$name" exceeded the maximum permitted unlock attempts and has been permanently erased from this device.';
}

class Purged implements Exception {
  @override
  String toString() =>
      'Unlock attempts across identities looked like an attack, so every identity has been erased from this device.';
}

class Attempts {
  int strikes;
  List<DateTime> failures;
  int quarantines;
  DateTime? until;

  Attempts({
    this.strikes = 0,
    List<DateTime>? failures,
    this.quarantines = 0,
    this.until,
  }) : failures = failures ?? <DateTime>[];

  factory Attempts.fromJson(Map<String, dynamic> input) {
    return Attempts(
      strikes: input['strikes'] as int? ?? 0,
      failures: (input['recentFailures'] as List<dynamic>? ?? const [])
          .map((entry) => DateTime.parse(entry as String))
          .toList(),
      quarantines: input['quarantineCount'] as int? ?? 0,
      until: input['quarantinedUntil'] != null
          ? DateTime.parse(input['quarantinedUntil'] as String)
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'strikes': strikes,
      'recentFailures': failures.map((time) => time.toIso8601String()).toList(),
      'quarantineCount': quarantines,
      'quarantinedUntil': until?.toIso8601String(),
    };
  }
}

class Session {
  static const FlutterSecureStorage storage = Database.keychain;
  static const key = 'sessions';

  static const int burst = 5;
  static const Duration window = Duration(minutes: 15);
  static const int limit = 10;
  static const Duration shortest = Duration(minutes: 1);
  static const Duration longest = Duration(minutes: 60);

  static Identity? user;
  static Timer? timer;

  static String? profile;

  static final StreamController<void> expired =
      StreamController<void>.broadcast();

  static bool get active => user != null;

  static String label(String name) => 'ledger:${Database.hash(name)}';

  static Future<List<String>> list() async {
    try {
      final raw = await storage.read(key: key);
      if (raw == null || raw.isEmpty) return [];
      return List<String>.from(json.decode(raw) as List);
    } catch (error) {
      developer.log(
        'Failed to read enrolled identity roster from secure storage',
        name: 'Session.sessions',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
      return [];
    }
  }

  static Future<void> erase(String name) async {
    try {
      final items = await list();
      items.remove(name);
      await storage.write(key: key, value: json.encode(items));
    } catch (error) {
      developer.log(
        'Failed to erase identity entry from roster in secure storage for profile: $name',
        name: 'Session.erase',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
    }
  }

  static Future<Attempts> ledger(String name) async {
    try {
      final raw = await storage.read(key: label(name));
      if (raw == null || raw.isEmpty) return Attempts();
      return Attempts.fromJson(json.decode(raw) as Map<String, dynamic>);
    } catch (error) {
      developer.log(
        'Failed to read failed-attempt ledger from secure storage for profile: $name',
        name: 'Session.ledger',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
      return Attempts();
    }
  }

  static Future<Duration?> quarantine(String name) async {
    final record = await ledger(name);
    final device = await Warden.remaining();
    Duration? own;
    if (record.until != null) {
      final remaining = record.until!.difference(DateTime.now());
      own = remaining.isNegative ? null : remaining;
    }
    if (own == null) return device;
    if (device == null) return own;
    return own > device ? own : device;
  }

  static Future<int> left(String name) async {
    final remaining = limit - (await ledger(name)).strikes;
    return remaining < 0 ? 0 : remaining;
  }

  static Future<void> purge({String? remaining}) async {
    try {
      await Database.dispose();
      for (final name in await list()) {
        if (name != remaining) await Database.erase(name);
      }
      final held = remaining == null ? null : Database.hash(remaining);
      final folder = Directory(await cipher.getDatabasesPath());
      if (await folder.exists()) {
        await for (final entry in folder.list()) {
          final base = entry.uri.pathSegments.last.split('.').first;
          if (entry is File &&
              base != held &&
              (entry.path.endsWith('.db') || entry.path.endsWith('.salt'))) {
            await entry.delete();
          }
        }
      }
      if (remaining == null) {
        final vault = await Locker.folder();
        if (await vault.exists()) await vault.delete(recursive: true);
        await Locker.sweep();
        await storage.deleteAll();
      } else {
        final keep = {Database.slot(remaining), Passkey.slot(remaining)};
        for (final entry in (await storage.readAll()).keys) {
          if (!keep.contains(entry)) await storage.delete(key: entry);
        }
        await storage.write(key: key, value: json.encode([remaining]));
      }
      await Keeper.erase();
      Warden.erase();
      developer.log(
        'Purged every identity, store and secret from this device',
        name: 'Session.purge',
        level: 1200,
      );
    } catch (error) {
      developer.log(
        'Failed to fully purge identities from this device',
        name: 'Session.purge',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
      rethrow;
    }
  }

  static Future<Identity> open(String name, String pass) async {
    final value = await Duress.match(pass);
    if (value != null) {
      await purge(remaining: value.name);
      final identity = await open(value.name, value.passphrase);
      try {
        await Ledger.check();
        await Locker.prune(
          (await Ledger.everything())
              .where((message) => message.attachment)
              .map((message) => message.id)
              .toSet(),
        );
      } catch (error) {
        developer.log(
          'Failed to prune attachments left by erased identities',
          name: 'Session.open',
          level: 1000,
          error: error,
        );
      }
      return identity;
    }

    final device = await Warden.remaining();
    if (device != null) {
      developer.log(
        'Refused unlock attempt for profile: $name because every identity on this device is locked for ${device.inSeconds} more seconds',
        name: 'Session.open',
        level: 900,
      );
      throw Quarantined(device);
    }

    final record = await ledger(name);
    final now = DateTime.now();

    if (record.until != null && now.isBefore(record.until!)) {
      final remaining = record.until!.difference(now);
      developer.log(
        'Refused unlock attempt for profile: $name because it remains quarantined for ${remaining.inSeconds} more seconds',
        name: 'Session.open',
        level: 900,
      );
      throw Quarantined(remaining);
    }

    try {
      final data = await Database.fetch(await Database.open(name, pass));

      if (data == null) {
        await Database.dispose();
        final error = Exception('Database record missing.');
        developer.log(
          'Target session database record missing or null for profile: $name',
          name: 'Session.open',
          level: 900,
          error: error,
          stackTrace: StackTrace.current,
        );
        throw error;
      }

      user = Identity.parse(data['seed'] as String);
      profile = name;

      try {
        await storage.delete(key: label(name));
        developer.log(
          'Cleared failed-attempt ledger after successful unlock for profile: $name',
          name: 'Session.forgive',
          level: 500,
        );
      } catch (error) {
        developer.log(
          'Failed to clear failed-attempt ledger for profile: $name',
          name: 'Session.forgive',
          level: 1000,
          error: error,
          stackTrace: StackTrace.current,
        );
      }

      await Warden.absolve(name);

      try {
        final items = await list();
        if (!items.contains(name)) {
          items.add(name);
          await storage.write(key: key, value: json.encode(items));
        }
      } catch (error) {
        developer.log(
          'Failed to enroll identity into roster in secure storage for profile: $name',
          name: 'Session.enroll',
          level: 1000,
          error: error,
          stackTrace: StackTrace.current,
        );
      }

      update();
      developer.log(
        'User session opened and identity loaded successfully for profile: $name',
        name: 'Session.open',
        level: 800,
      );
      return user!;
    } catch (error) {
      if (error is Quarantined || error is Annihilated || error is Purged) {
        rethrow;
      }

      await Database.dispose();

      final result = await Warden.record(name, pass);
      if (result == Verdict.purge) {
        developer.log(
          'Unlock attempts across identities look like an attack, purging every identity on this device',
          name: 'Session.open',
          level: 1200,
        );
        await purge();
        throw Purged();
      }

      record.strikes += 1;
      record.failures = [
        ...record.failures.where((time) => now.difference(time) <= window),
        now,
      ];

      developer.log(
        'Failed to open and authenticate user session for profile: $name (strike ${record.strikes} of $limit)',
        name: 'Session.open',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );

      if (record.strikes >= limit) {
        developer.log(
          'Exceeded maximum lifetime unlock attempts for profile: $name, initiating permanent identity annihilation',
          name: 'Session.open',
          level: 1200,
          error: error,
          stackTrace: StackTrace.current,
        );

        try {
          await Database.erase(name);
          await erase(name);
          await storage.delete(key: label(name));
          developer.log(
            'Permanently annihilated identity and associated failed-attempt ledger for profile: $name',
            name: 'Session.annihilate',
            level: 1200,
          );
        } catch (error) {
          developer.log(
            'Failed to fully annihilate identity and ledger for profile: $name',
            name: 'Session.annihilate',
            level: 1000,
            error: error,
            stackTrace: StackTrace.current,
          );
          rethrow;
        }

        throw Annihilated(name);
      }

      if (record.failures.length >= burst) {
        record.quarantines += 1;
        var duration = shortest * math.pow(2, record.quarantines - 1).toInt();
        if (duration > longest) {
          duration = longest;
        }
        record.until = now.add(duration);
        record.failures = [];

        try {
          await storage.write(
            key: label(name),
            value: json.encode(record.toJson()),
          );
        } catch (error) {
          developer.log(
            'Failed to persist failed-attempt ledger to secure storage for profile: $name',
            name: 'Session.persist',
            level: 1000,
            error: error,
            stackTrace: StackTrace.current,
          );
        }

        developer.log(
          'Too many failed unlock attempts within the throttle window for profile: $name, enforcing quarantine of ${duration.inSeconds} seconds',
          name: 'Session.open',
          level: 1000,
        );

        throw Quarantined(duration);
      }

      try {
        await storage.write(
          key: label(name),
          value: json.encode(record.toJson()),
        );
      } catch (error) {
        developer.log(
          'Failed to persist failed-attempt ledger to secure storage for profile: $name',
          name: 'Session.persist',
          level: 1000,
          error: error,
          stackTrace: StackTrace.current,
        );
      }

      if (result == Verdict.lockout) {
        throw Quarantined(await Warden.remaining() ?? Warden.shortest);
      }
      rethrow;
    }
  }

  static Future<Identity> compose(
    String name,
    String pass,
    Identity identity,
    String seed,
  ) async {
    try {
      await Database.save(await Database.open(name, pass), identity, seed);

      try {
        final items = await list();
        if (!items.contains(name)) {
          items.add(name);
          await storage.write(key: key, value: json.encode(items));
        }
      } catch (error) {
        developer.log(
          'Failed to enroll identity into roster in secure storage for profile: $name',
          name: 'Session.enroll',
          level: 1000,
          error: error,
          stackTrace: StackTrace.current,
        );
      }

      if (!(await list()).contains(name)) {
        throw StateError(
          'The identity could not be saved to secure storage on this device.',
        );
      }

      try {
        await storage.delete(key: label(name));
        developer.log(
          'Cleared failed-attempt ledger after successful unlock for profile: $name',
          name: 'Session.forgive',
          level: 500,
        );
      } catch (error) {
        developer.log(
          'Failed to clear failed-attempt ledger for profile: $name',
          name: 'Session.forgive',
          level: 1000,
          error: error,
          stackTrace: StackTrace.current,
        );
      }

      user = identity;
      profile = name;
      update();
      developer.log(
        'New user session composed and persisted successfully for profile: $name',
        name: 'Session.compose',
        level: 800,
      );
      return user!;
    } catch (error) {
      developer.log(
        'Failed to compose new user session and database for profile: $name',
        name: 'Session.compose',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
      rethrow;
    }
  }

  static void update() {
    timer?.cancel();
    timer = Timer(const Duration(minutes: 10), () => dispose());
  }

  static Future<void> dispose() async {
    try {
      timer?.cancel();
      timer = null;
      final unlocked = user != null;
      user = null;
      profile = null;
      await Database.dispose();
      if (unlocked) expired.add(null);
      developer.log(
        'Disposed active session and wiped user identity credentials from memory',
        name: 'Session.dispose',
        level: 500,
      );
    } catch (error) {
      developer.log(
        'Failed to cleanly dispose user session context',
        name: 'Session.dispose',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
    }
  }
}
