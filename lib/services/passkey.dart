import 'dart:convert';
import 'dart:developer' as developer;
import 'package:flutter/services.dart';
import 'package:zephyron/enums.dart';
import 'package:zephyron/sql/database.dart';

/// Thrown when the phone no longer holds the key behind a passkey, as
/// happens when a new fingerprint or face is added or the screen lock is
/// turned off. The passkey is forgotten and the passphrase still works.
class Forgotten implements Exception {
  const Forgotten();
}

/// Unlocks an identity with the phone's own fingerprint, face or screen
/// lock, through a small channel: an AES key in the Android Keystore's
/// secure hardware, or a P-256 key in the iOS Secure Enclave. The
/// passphrase is sealed to that key, which never leaves the hardware and
/// only opens it once the person proves it is them, so the sealed copy kept
/// here is worthless anywhere but this phone.
class Passkey {
  static const MethodChannel link = MethodChannel('passkey');
  static const storage = Database.keychain;

  /// Where [name]'s sealed passphrase is kept.
  static String slot(String name) => 'passkey:${Database.hash(name)}';

  /// The name of [name]'s key in the phone's secure hardware.
  static String alias(String name) => 'zephyron.passkey.${Database.hash(name)}';

  static Future<Support> support() async {
    try {
      final answer = await link.invokeMethod<String>('support');
      return Support.values.firstWhere(
        (entry) => entry.name == answer,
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

  /// Whether [name] has a passkey on this phone.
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

  /// Seals [passphrase] to a new key for [name], once the person proves it
  /// is them. False when they turned the prompt down.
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

  /// [name]'s passphrase, once the person proves it is them, or null when
  /// they turned the prompt down. Throws [Forgotten] when the phone no
  /// longer holds the key.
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
        await forget(name);
        throw const Forgotten();
      }
      rethrow;
    }
  }

  /// Removes [name]'s passkey: the key in the hardware and the sealed copy.
  static Future<void> forget(String name) async {
    try {
      await link.invokeMethod<void>('forget', {'alias': alias(name)});
    } on MissingPluginException {
      // Platforms without the native side hold no key.
    } catch (error) {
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
