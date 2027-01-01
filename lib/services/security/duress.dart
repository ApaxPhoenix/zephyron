import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:zephyron/services/security/locker.dart';
import 'package:zephyron/services/store/database.dart';

class Duress {
  static FlutterSecureStorage storage = Database.keychain;
  static const key = 'duress';

  static Future<Uint8List> expand(String passphrase, List<int> salt) async {
    return Uint8List.fromList(
      await (await Argon2id(
            parallelism: 2,
            memory: 32768,
            iterations: 3,
            hashLength: 32,
          ).deriveKeyFromPassword(password: passphrase, nonce: salt))
          .extractBytes(),
    );
  }

  static Future<bool> armed() async =>
      (await storage.read(key: key))?.isNotEmpty ?? false;

  static Future<String?> decoy() async {
    try {
      final raw = await storage.read(key: key);
      if (raw == null || raw.isEmpty) return null;
      return (json.decode(raw) as Map)['decoy'] as String?;
    } catch (_) {
      return null;
    }
  }

  static Future<void> arm(String name, String passphrase, String duress) async {
    final salt = Locker.random(16);
    final nonce = Locker.random(12);
    final sealed = await Locker.encrypt(
      Uint8List.fromList(utf8.encode(passphrase)),
      await expand(duress, salt),
      nonce,
    );
    await storage.write(
      key: key,
      value: json.encode({
        'decoy': name,
        'salt': base64.encode(salt),
        'nonce': base64.encode(nonce),
        'sealed': base64.encode(sealed),
      }),
    );
    developer.log(
      'Armed a duress passphrase for a decoy identity',
      name: 'Duress.arm',
      level: 800,
    );
  }

  static Future<void> disarm() => storage.delete(key: key);

  static Future<({String name, String passphrase})?> match(String guess) async {
    Map<String, dynamic>? record;
    try {
      final raw = await storage.read(key: key);
      if (raw != null && raw.isNotEmpty) {
        record = Map<String, dynamic>.from(json.decode(raw) as Map);
      }
    } catch (_) {}

    final expanded = await expand(
      guess,
      record == null
          ? Locker.random(16)
          : base64.decode(record['salt'] as String),
    );
    if (record == null) return null;

    try {
      return (
        name: record['decoy'] as String,
        passphrase: utf8.decode(
          await Locker.decrypt(
            base64.decode(record['sealed'] as String),
            expanded,
            base64.decode(record['nonce'] as String),
          ),
        ),
      );
    } on SecretBoxAuthenticationError {
      return null;
    }
  }
}
