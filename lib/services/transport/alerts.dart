import 'dart:convert';
import 'dart:developer' as developer;
import 'package:crypto/crypto.dart' as hashing;
import 'package:flutter/services.dart';

class Alerts {
  static const MethodChannel link = MethodChannel('alerts');

  static const int held = 2;

  static int slot(String peer) {
    final digest = hashing.sha256.convert(utf8.encode(peer)).bytes;
    return 1000 + ((digest[0] << 16 | digest[1] << 8 | digest[2]) % 1000000);
  }

  static String count(int count) =>
      count == 1 ? 'Sent you a message' : 'Sent you $count messages';

  static Future<void> call(String method, [Object? arguments]) async {
    try {
      await link.invokeMethod<void>(method, arguments);
    } catch (error) {
      if (error is MissingPluginException) return;
      developer.log(
        'Notification call $method failed',
        name: 'Alerts.call',
        level: 800,
        error: error,
      );
    }
  }

  static bool asked = false;

  static Future<bool> grant() async {
    asked = true;
    try {
      return await link.invokeMethod<bool>('permit') ?? false;
    } on MissingPluginException {
      return false;
    } catch (error) {
      developer.log(
        'Notification permission request failed',
        name: 'Alerts.permit',
        level: 800,
        error: error,
      );
      return false;
    }
  }

  static Future<void> show(int id, String title, String text) =>
      call('show', {'id': id, 'title': title, 'text': text});

  static Future<void> cancel(int id) => call('cancel', {'id': id});

  static Future<void> stand(bool on) => call('stand', {'on': on});
}
