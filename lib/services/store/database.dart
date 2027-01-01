import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' hide Hmac;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart';
import 'package:sqflite_sqlcipher/sqflite.dart' as cipher;
import 'package:zephyron/models/person/identity.dart';
import 'package:zephyron/services/security/passkey.dart';

class Database {
  static cipher.Database? vault;

  static const FlutterSecureStorage keychain = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  static String hash(String text) {
    return sha256.convert(utf8.encode(text)).toString();
  }

  static String slot(String name) => 'anchor:${hash(name)}';

  static String bind(String passphrase, List<int> anchor) =>
      Hmac(sha256, anchor).convert(utf8.encode(passphrase)).toString();

  static Future<({Uint8List value, bool bound})?> anchor(String name) async {
    final raw = await keychain.read(key: slot(name));
    if (raw == null || raw.isEmpty) return null;
    final data = Map<String, dynamic>.from(json.decode(raw) as Map);
    return (
      value: base64.decode(data['value'] as String),
      bound: data['bound'] as bool? ?? false,
    );
  }

  static Future<Uint8List> create(String name, {required bool limit}) async {
    final random = Random.secure();
    final value = Uint8List.fromList(
      List<int>.generate(32, (_) => random.nextInt(256)),
    );
    await keychain.write(
      key: slot(name),
      value: json.encode({'value': base64.encode(value), 'bound': limit}),
    );
    return value;
  }

  static Future<void> settle(String name, Uint8List value) => keychain.write(
    key: slot(name),
    value: json.encode({'value': base64.encode(value), 'bound': true}),
  );

  static Future<Uint8List> salt(String path) async {
    try {
      final file = File('$path.salt');
      if (await file.exists()) {
        return await file.readAsBytes();
      }
      final random = Random.secure();
      final bytes = Uint8List.fromList(
        List<int>.generate(16, (_) => random.nextInt(256)),
      );
      await file.writeAsBytes(bytes, flush: true);
      return bytes;
    } catch (error) {
      developer.log(
        'Failed to read or generate encryption salt file at path: $path.salt',
        name: 'Database.salt',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
      rethrow;
    }
  }

  static Future<String> key(String passphrase, Uint8List bytes) async {
    try {
      final array = Uint8List.fromList(
        await (await Argon2id(
              parallelism: 2,
              memory: 32768,
              iterations: 3,
              hashLength: 32,
            ).deriveKeyFromPassword(password: passphrase, nonce: bytes))
            .extractBytes(),
      );
      final text = array
          .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
          .join();

      array.fillRange(0, array.length, 0);

      return "x'$text'";
    } catch (error) {
      developer.log(
        'Failed to derive database encryption key via Argon2id',
        name: 'Database.key',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
      rethrow;
    }
  }

  static Future<void> drop(String route) async {
    try {
      final database = File(route);
      if (await database.exists()) {
        await database.delete();
      }
      final peer = File('$route.salt');
      if (await peer.exists()) {
        await peer.delete();
      }
      developer.log(
        'Discarded stale database and salt files at route: $route',
        name: 'Database.discard',
        level: 500,
      );
    } catch (error) {
      developer.log(
        'Failed to discard stale database and salt files at route: $route',
        name: 'Database.discard',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
    }
  }

  static Future<void> erase(String name) async {
    try {
      await dispose();
      await drop(join(await cipher.getDatabasesPath(), '${hash(name)}.db'));
      await keychain.delete(key: slot(name));
      await Passkey.erase(name);
      developer.log(
        'Deleted local encrypted database for profile: $name',
        name: 'Database.wipe',
        level: 900,
      );
    } catch (error) {
      developer.log(
        'Failed to delete local encrypted database for profile: $name',
        name: 'Database.wipe',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
      rethrow;
    }
  }

  static Future<bool> verify(String name, String passphrase) async {
    try {
      final route = join(await cipher.getDatabasesPath(), '${hash(name)}.db');
      final held = await anchor(name);
      if (held == null || !await File(route).exists()) return false;
      final probe = await cipher.openDatabase(
        route,
        password: await key(bind(passphrase, held.value), await salt(route)),
        readOnly: true,
        singleInstance: false,
      );
      try {
        await probe.rawQuery('SELECT count(*) FROM sqlite_master');
        return true;
      } finally {
        await probe.close();
      }
    } catch (_) {
      return false;
    }
  }

  static Future<cipher.Database> open(String name, String passphrase) async {
    try {
      if (vault != null && vault!.isOpen) {
        await dispose();
      }

      final folder = await cipher.getDatabasesPath();
      await Directory(folder).create(recursive: true);

      final route = join(folder, '${hash(name)}.db');
      final open = await File(route).exists();

      Future<cipher.Database> unseal(String secret) async {
        return cipher.openDatabase(
          route,
          password: await key(secret, await salt(route)),
          version: 1,
          onCreate: (cipher.Database instance, int version) async {
            await instance.execute('''
          CREATE TABLE identity (
            identifier INTEGER PRIMARY KEY AUTOINCREMENT,
            address TEXT NOT NULL,
            seed TEXT NOT NULL,
            private TEXT NOT NULL,
            created TIMESTAMP DEFAULT CURRENT_TIMESTAMP
          )
        ''');
            await instance.execute('''
          CREATE TABLE messages (
            identifier INTEGER PRIMARY KEY AUTOINCREMENT,
            sender TEXT NOT NULL,
            text TEXT NOT NULL,
            time TIMESTAMP DEFAULT CURRENT_TIMESTAMP
          )
        ''');
          },
        );
      }

      final held = await anchor(name);

      if (!open) {
        try {
          vault = await unseal(
            bind(passphrase, await create(name, limit: true)),
          );
        } catch (error) {
          developer.log(
            'Initial provisioning attempt failed for brand-new identity store, discarding partial artifacts and retrying once for profile: $name',
            name: 'Database.open',
            level: 900,
            error: error,
            stackTrace: StackTrace.current,
          );
          await drop(route);
          vault = await unseal(
            bind(passphrase, await create(name, limit: true)),
          );
        }
      } else if (held != null && held.bound) {
        vault = await unseal(bind(passphrase, held.value));
      } else {
        if (held != null) {
          try {
            vault = await unseal(bind(passphrase, held.value));
            await settle(name, held.value);
          } catch (_) {
            vault = null;
          }
        }
        if (vault == null) {
          final legacy = await unseal(passphrase);
          final value = held?.value ?? (await create(name, limit: false));
          final bytes = await salt(route);
          await legacy.execute(
            'PRAGMA rekey = "${await key(bind(passphrase, value), bytes)}"',
          );
          await settle(name, value);
          vault = legacy;
          developer.log(
            'Rekeyed legacy identity store to a device-bound key for profile: $name',
            name: 'Database.open',
            level: 800,
          );
        }
      }

      developer.log(
        'SQLCipher database instance opened successfully for target profile: $name',
        name: 'Database.open',
        level: 800,
      );
      return vault!;
    } catch (error) {
      developer.log(
        'Failed to open or initialize SQLCipher encrypted database for profile: $name',
        name: 'Database.open',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
      rethrow;
    }
  }

  static Future<void> save(
    cipher.Database instance,
    Identity identity,
    String seed,
  ) async {
    try {
      await instance.insert('identity', {
        'address': identity.address,
        'seed': seed,
        'private': identity.private,
      }, conflictAlgorithm: cipher.ConflictAlgorithm.replace);
      developer.log(
        'Successfully persisted identity record into local database table',
        name: 'Database.save',
        level: 800,
      );
    } catch (error) {
      developer.log(
        'Failed to insert identity record into database table',
        name: 'Database.save',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
      rethrow;
    }
  }

  static Future<Map<String, dynamic>?> fetch(cipher.Database instance) async {
    try {
      final rows = await instance.query('identity', limit: 1);
      if (rows.isNotEmpty) return rows.first;
      return null;
    } catch (error) {
      developer.log(
        'Failed to execute fetch query for identity record from database',
        name: 'Database.fetch',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
      rethrow;
    }
  }

  static Future<void> dispose() async {
    try {
      if (vault != null) {
        await vault!.close();
        vault = null;
        developer.log(
          'Closed and cleared active SQLCipher database instance',
          name: 'Database.dispose',
          level: 500,
        );
      }
    } catch (error) {
      developer.log(
        'Failed to cleanly close SQLCipher database connection during dispose',
        name: 'Database.dispose',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
    }
  }
}
