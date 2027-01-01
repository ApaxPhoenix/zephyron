import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite_sqlcipher/sqflite.dart' as cipher;
import 'package:zephyron/services/keeper.dart';
import 'package:zephyron/services/duress.dart';
import 'package:zephyron/services/locker.dart';
import 'package:zephyron/services/passkey.dart';
import 'package:zephyron/services/warden.dart';
import 'package:zephyron/sql/database.dart';
import 'package:zephyron/sql/ledger.dart';
import 'package:zephyron/models/identity.dart';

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
      'recentFailures': failures
          .map((moment) => moment.toIso8601String())
          .toList(),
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
  static const int ceiling = 10;
  static const Duration shortest = Duration(minutes: 1);
  static const Duration longest = Duration(minutes: 60);

  static Identity? user;
  static Timer? timer;

  static String? profile;

  static final StreamController<void> expired =
      StreamController<void>.broadcast();

  static bool get active => user != null;

  static String label(String name) => 'ledger:${Database.hash(name)}';

  static Future<List<String>> sessions() async {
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
      final items = await sessions();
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
    final record = await ledger(name);
    final remaining = ceiling - record.strikes;
    return remaining < 0 ? 0 : remaining;
  }

  /// Erases every identity, its messages and attachments, and every secret
  /// this app keeps in secure storage. With [spare], that one identity and
  /// its anchor survive and the roster is left listing only it.
  static Future<void> purge({String? spare}) async {
    try {
      await Database.dispose();
      for (final name in await sessions()) {
        if (name != spare) await Database.wipe(name);
      }
      final kept = spare == null ? null : Database.hash(spare);
      final folder = Directory(await cipher.getDatabasesPath());
      if (await folder.exists()) {
        await for (final entry in folder.list()) {
          final base = entry.uri.pathSegments.last.split('.').first;
          if (entry is File &&
              base != kept &&
              (entry.path.endsWith('.db') || entry.path.endsWith('.salt'))) {
            await entry.delete();
          }
        }
      }
      if (spare == null) {
        final vault = await Locker.folder();
        if (await vault.exists()) await vault.delete(recursive: true);
        await Locker.sweep();
        await storage.deleteAll();
      } else {
        // The identity that survives keeps its passkey, so it opens as if
        // nothing happened.
        final keep = {Database.slot(spare), Passkey.slot(spare)};
        for (final entry in (await storage.readAll()).keys) {
          if (!keep.contains(entry)) await storage.delete(key: entry);
        }
        await storage.write(key: key, value: json.encode([spare]));
      }
      await Keeper.wipe();
      Warden.forget();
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
    final coerced = await Duress.match(pass);
    if (coerced != null) {
      // Erases everything but the decoy, then opens it as a normal unlock.
      await purge(spare: coerced.name);
      final identity = await open(coerced.name, coerced.passphrase);
      try {
        await Ledger.ensure();
        final kept = (await Ledger.everything())
            .where((message) => message.attachment)
            .map((message) => message.id)
            .toSet();
        await Locker.prune(kept);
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
      final base = await Database.open(name, pass);
      final data = await Database.fetch(base);

      if (data == null) {
        await Database.dispose();
        final exception = Exception('Database record missing.');
        developer.log(
          'Target session database record missing or null for profile: $name',
          name: 'Session.open',
          level: 900,
          error: exception,
          stackTrace: StackTrace.current,
        );
        throw exception;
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
        final items = await sessions();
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

      touch();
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

      final verdict = await Warden.record(name, pass);
      if (verdict == Verdict.purge) {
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
        ...record.failures.where((moment) => now.difference(moment) <= window),
        now,
      ];

      developer.log(
        'Failed to open and authenticate user session for profile: $name (strike ${record.strikes} of $ceiling)',
        name: 'Session.open',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );

      if (record.strikes >= ceiling) {
        developer.log(
          'Exceeded maximum lifetime unlock attempts for profile: $name, initiating permanent identity annihilation',
          name: 'Session.open',
          level: 1200,
          error: error,
          stackTrace: StackTrace.current,
        );

        try {
          await Database.wipe(name);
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
        final multiplier = math.pow(2, record.quarantines - 1).toInt();
        var duration = shortest * multiplier;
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

      if (verdict == Verdict.lockout) {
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
      final base = await Database.open(name, pass);
      await Database.save(base, identity, seed);

      try {
        final items = await sessions();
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

      if (!(await sessions()).contains(name)) {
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
      touch();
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

  static void touch() {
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
