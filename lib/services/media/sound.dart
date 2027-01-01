import 'dart:developer' as developer;
import 'dart:typed_data';
import 'package:flutter/services.dart';

class Sound {
  static const MethodChannel link = MethodChannel('sound');

  static Future<bool> open(int rate) async {
    try {
      await link.invokeMethod<void>('open', {'rate': rate});
      return true;
    } on MissingPluginException {
      return false;
    } catch (error) {
      developer.log(
        'Could not open the speaker for live audio',
        name: 'Sound.open',
        level: 900,
        error: error,
      );
      return false;
    }
  }

  static Future<void> feed(Int16List samples) async {
    try {
      await link.invokeMethod<void>('feed', {
        'pcm': Uint8List.view(
          samples.buffer,
          samples.offsetInBytes,
          samples.lengthInBytes,
        ),
      });
    } catch (_) {}
  }

  static Future<void> close() async {
    try {
      await link.invokeMethod<void>('close');
    } catch (_) {}
  }
}
