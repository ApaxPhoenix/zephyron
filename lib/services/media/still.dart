import 'dart:developer' as developer;
import 'package:flutter/services.dart';

class Still {
  static const MethodChannel link = MethodChannel('media');

  static const int limit = 64 * 1024;

  static Future<({Duration duration, int width, int height})> check(
    String path,
  ) async {
    try {
      final detail = await link.invokeMapMethod<String, Object?>('probe', {
        'path': path,
      });
      int read(String key) => (detail?[key] as num?)?.toInt() ?? 0;
      return (
        duration: Duration(milliseconds: read('duration')),
        width: read('width'),
        height: read('height'),
      );
    } catch (_) {
      return (duration: Duration.zero, width: 0, height: 0);
    }
  }

  static Future<Uint8List?> pick(String path, {int width = 480}) async {
    try {
      final bytes = await link.invokeMethod<Uint8List>('thumbnail', {
        'path': path,
        'width': width,
      });
      if (bytes == null || bytes.isEmpty || bytes.length > limit) return null;
      return bytes;
    } on MissingPluginException {
      return null;
    } catch (error) {
      developer.log(
        'Could not make a thumbnail for a video',
        name: 'Still.grab',
        level: 800,
        error: error,
      );
      return null;
    }
  }
}
