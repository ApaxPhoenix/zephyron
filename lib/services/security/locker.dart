import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as hashing;
import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';
import 'package:zephyron/models/chat/message.dart';

class Locker {
  static const int limit = 25 * 1024 * 1024;
  static const int budget = 48 * 1024 * 1024;

  static final LinkedHashMap<String, Uint8List> cache = LinkedHashMap();
  static int cached = 0;

  static Future<Directory> folder() async {
    final folder = Directory(
      '${(await getApplicationSupportDirectory()).path}/vault',
    );
    if (!await folder.exists()) await folder.create(recursive: true);
    return folder;
  }

  static Future<Directory> queue() async {
    final folder = Directory('${(await getTemporaryDirectory()).path}/outbox');
    if (!await folder.exists()) await folder.create(recursive: true);
    return folder;
  }

  static String slot(String id) =>
      '${hashing.sha256.convert(utf8.encode(id))}.bin';

  static Uint8List random(int length) {
    final source = Random.secure();
    return Uint8List.fromList(
      List<int>.generate(length, (_) => source.nextInt(256)),
    );
  }

  static Future<Uint8List> encrypt(
    Uint8List clear,
    Uint8List key,
    Uint8List nonce,
  ) async {
    final box = await AesGcm.with256bits().encrypt(
      clear,
      secretKey: SecretKey(key),
      nonce: nonce,
    );
    return Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
  }

  static Future<Uint8List> decrypt(
    Uint8List sealed,
    Uint8List key,
    Uint8List nonce,
  ) async {
    final split = sealed.length - 16;
    return Uint8List.fromList(
      await AesGcm.with256bits().decrypt(
        SecretBox(
          sealed.sublist(0, split),
          nonce: nonce,
          mac: Mac(sealed.sublist(split)),
        ),
        secretKey: SecretKey(key),
      ),
    );
  }

  static Future<Map<String, dynamic>> write(String id, Uint8List clear) async {
    final key = random(32);
    final nonce = random(12);
    final sealed = await Isolate.run(() => encrypt(clear, key, nonce));
    await File(
      '${(await folder()).path}/${slot(id)}',
    ).writeAsBytes(sealed, flush: true);
    if (clear.length <= budget ~/ 4) {
      cache[id] = clear;
      cached += clear.length;
      while (cached > budget && cache.isNotEmpty) {
        cached -= cache.remove(cache.keys.first)!.length;
      }
    }
    return {
      'key': base64.encode(key),
      'nonce': base64.encode(nonce),
      'sha': hashing.sha256.convert(clear).toString(),
    };
  }

  static Future<Uint8List> load(Message message) =>
      read(message.id, message.meta);

  static Future<Uint8List> read(String id, Map<String, dynamic> meta) async {
    final match = cache.remove(id);
    if (match != null) {
      cache[id] = match;
      return match;
    }
    final key = base64.decode(meta['key'] as String);
    final nonce = base64.decode(meta['nonce'] as String);
    final sealed = await File(
      '${(await folder()).path}/${slot(id)}',
    ).readAsBytes();
    final clear = await Isolate.run(() => decrypt(sealed, key, nonce));
    if (clear.length <= budget ~/ 4) {
      cache[id] = clear;
      cached += clear.length;
      while (cached > budget && cache.isNotEmpty) {
        cached -= cache.remove(cache.keys.first)!.length;
      }
    }
    return clear;
  }

  static Future<File> stage(String id, String name, Uint8List clear) async {
    final file = File(
      '${(await queue()).path}/$id-${name.replaceAll(RegExp(r'[^\w.\- ]'), '_')}',
    );
    if (!await file.exists()) await file.writeAsBytes(clear, flush: true);
    return file;
  }

  static Future<void> drop(Message message) async {
    final match = cache.remove(message.id);
    if (match != null) cached -= match.length;
    try {
      final file = File('${(await folder()).path}/${slot(message.id)}');
      if (await file.exists()) await file.delete();
    } catch (error) {
      developer.log(
        'Failed to delete encrypted attachment from disk',
        name: 'Locker.discard',
        level: 900,
        error: error,
      );
    }
  }

  static Future<File> export(Message message) async {
    final clear = await load(message);
    final file = File(
      '${(await queue()).path}/${message.name.replaceAll(RegExp(r'[^\w.\- ]'), '_')}',
    );
    await file.writeAsBytes(clear, flush: true);
    return file;
  }

  static Future<void> prune(Set<String> keys) async {
    final keep = keys.map(slot).toSet();
    await for (final entry in (await folder()).list()) {
      if (entry is File && !keep.contains(entry.uri.pathSegments.last)) {
        await entry.delete();
      }
    }
    cache.clear();
    cached = 0;
  }

  static Future<void> sweep() async {
    cache.clear();
    cached = 0;
    try {
      final folder = await queue();
      if (await folder.exists()) await folder.delete(recursive: true);
    } catch (_) {}
  }

  static String mime(String name) {
    return switch ((name.contains('.')
        ? name.split('.').last.toLowerCase()
        : '')) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'gif' => 'image/gif',
      'webp' => 'image/webp',
      'heic' => 'image/heic',
      'pdf' => 'application/pdf',
      'zip' => 'application/zip',
      'txt' || 'md' => 'text/plain',
      'mp3' => 'audio/mpeg',
      'm4a' || 'aac' => 'audio/mp4',
      'ogg' || 'opus' => 'audio/ogg',
      'wav' => 'audio/wav',
      'mp4' => 'video/mp4',
      'mov' => 'video/quicktime',
      'webm' => 'video/webm',
      '3gp' => 'video/3gpp',
      'doc' || 'docx' => 'application/msword',
      _ => 'application/octet-stream',
    };
  }
}
