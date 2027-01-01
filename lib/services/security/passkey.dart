import 'dart:convert';
import 'dart:developer' as developer;
import 'package:flutter/services.dart';
import 'package:zephyron/services/security/enums.dart';
import 'package:zephyron/services/store/database.dart';

class Forgotten implements Exception {
  const Forgotten();
}

class Passkey {
  static const MethodChannel link = MethodChannel('passkey');
  static const storage = Database.keychain;

  static String slot(String name) => 'passkey:${Database.hash(name)}';

  static String alias(String name) => 'zephyron.passkey.${Database.hash(name)}';

  static Future<Support> support() async {
    try {
      final reply = await link.invokeMethod<String>('support');
      return Support.values.firstWhere(
        (entry) => entry.name == reply,
        orElse: () => Support.unsupported,
      );
    } on MissingPluginException {
      return Support.unsupported;
    } catch (error) {
      developer.log(
        'Failed to ask whether this phone can hold a passkey',
        name: 'Passkey.support',
        level: 900,
        error: error,
      );
      return Support.unsupported;
    }
  }

  static Future<bool> enrolled(String name) async {
    try {
      return await storage.containsKey(key: slot(name));
    } catch (error) {
      developer.log(
        'Failed to check for a passkey',
        name: 'Passkey.enrolled',
        level: 900,
        error: error,
      );
      return false;
    }
  }

  static Future<bool> enroll(String name, String passphrase) async {
    final sealed = await link.invokeMethod<Uint8List>('seal', {
      'alias': alias(name),
      'secret': passphrase,
      'title': 'Set up your passkey',
      'reason': 'Unlock $name with your fingerprint, face or screen lock',
    });
    if (sealed == null) return false;
    await storage.write(key: slot(name), value: base64.encode(sealed));
    developer.log(
      'Sealed the passphrase to a new passkey',
      name: 'Passkey.enroll',
      level: 800,
    );
    return true;
  }

  static Future<String?> unlock(String name) async {
    final raw = await storage.read(key: slot(name));
    if (raw == null) throw const Forgotten();
    try {
      return await link.invokeMethod<String>('unseal', {
        'alias': alias(name),
        'sealed': base64.decode(raw),
        'title': 'Unlock $name',
        'reason': 'Use your fingerprint, face or screen lock',
      });
    } on PlatformException catch (error) {
      if (error.code == 'missing' || error.code == 'invalidated') {
        await erase(name);
        throw const Forgotten();
      }
      rethrow;
    }
  }

  static Future<void> erase(String name) async {
    try {
      await link.invokeMethod<void>('forget', {'alias': alias(name)});
    } catch (error) {
      if (error is MissingPluginException) return;
      developer.log(
        'Failed to remove a passkey from secure hardware',
        name: 'Passkey.forget',
        level: 900,
        error: error,
      );
    }
    try {
      await storage.delete(key: slot(name));
    } catch (error) {
      developer.log(
        'Failed to remove a sealed passphrase',
        name: 'Passkey.forget',
        level: 900,
        error: error,
      );
    }
  }
}
