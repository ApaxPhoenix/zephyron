import 'dart:io';
import 'package:flutter/services.dart';

class Picked {
  final String path;
  final String name;
  final String mime;
  final int size;

  const Picked({
    required this.path,
    required this.name,
    required this.mime,
    required this.size,
  });

  File get file => File(path);

  Future<Uint8List> bytes() async {
    final data = await file.readAsBytes();
    try {
      await file.delete();
    } catch (_) {}
    return data;
  }

  Future<void> drop() async {
    try {
      await file.delete();
    } catch (_) {}
  }
}

class Explorer {
  static const MethodChannel link = MethodChannel('explorer');

  static Future<Picked?> picture({
    bool camera = false,
    bool front = false,
    int limit = 2560,
    int quality = 88,
  }) => pick(camera ? 'camera' : 'photo', {
    'limit': limit,
    'quality': quality,
    'front': front,
  });

  static Future<bool> camera({required bool ask}) async {
    try {
      return await link.invokeMethod<bool>('allowed', {'ask': ask}) ?? true;
    } on MissingPluginException {
      return true;
    }
  }

  static Future<Picked?> video() => pick('video', const {});

  static Future<Picked?> file({String type = '*/*'}) =>
      pick('file', {'type': type});

  static Future<bool> save(
    String name,
    List<int> bytes, {
    String mime = 'application/octet-stream',
  }) async {
    return (await link.invokeMethod<bool>('save', {
          'name': name,
          'mime': mime,
          'bytes': Uint8List.fromList(bytes),
        })) ??
        false;
  }

  static Future<Picked?> pick(
    String method,
    Map<String, Object> arguments,
  ) async {
    final result = await link.invokeMapMethod<String, Object?>(
      method,
      arguments,
    );
    if (result == null) return null;
    return Picked(
      path: result['path'] as String,
      name: result['name'] as String? ?? 'file',
      mime: result['mime'] as String? ?? 'application/octet-stream',
      size: (result['size'] as num?)?.toInt() ?? 0,
    );
  }
}
