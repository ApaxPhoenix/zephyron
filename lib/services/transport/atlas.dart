import 'dart:collection';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math';
import 'package:cloudflare/cloudflare.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class Refusal implements Exception {
  final String reason;

  const Refusal(this.reason);

  @override
  String toString() => reason;
}

class Atlas extends ChangeNotifier {
  static final Atlas instance = Atlas(
    R2API(
      accountId: const String.fromEnvironment('CLOUDFLARE_ACCOUNT_ID'),
      credentials: const R2Credentials(
        accessKeyId: String.fromEnvironment('R2_ACCESS_KEY_ID'),
        secretAccessKey: String.fromEnvironment('R2_SECRET_ACCESS_KEY'),
      ),
    ),
  );

  static int block = 8 * 1024 * 1024;
  static Duration patience = const Duration(seconds: 30);
  static Duration pause = const Duration(seconds: 1);

  final R2API bucket;

  int whole = 0;
  int done = 0;
  bool ready = false;
  bool halted = false;
  String? trouble;
  HttpClient? client;
  Future<void>? running;
  DateTime told = DateTime(0);

  Atlas(this.bucket);

  static String size(num bytes) => bytes >= 1e9
      ? '${(bytes / 1e9).toStringAsFixed(1)} GB'
      : '${(bytes / 1e6).toStringAsFixed(0)} MB';

  Future<void> fetch() => running ??= sync().whenComplete(() => running = null);

  Future<void> stop() async {
    halted = true;
    client?.close(force: true);
    await running;
  }

  Future<void> sync() async {
    whole = 0;
    done = 0;
    ready = false;
    halted = false;
    trouble = null;
    client = HttpClient()
      ..autoUncompress = false
      ..connectionTimeout = patience;
    notifyListeners();
    try {
      final folder = (await getApplicationDocumentsDirectory()).path.replaceAll(
        r'\',
        '/',
      );
      final items = await list();
      whole = items.fold(0, (total, item) => total + (item.size ?? 0));

      final missing = <R2Object>[];
      for (final item in items) {
        final file = File('$folder/${item.key}');
        if (await file.exists() && await file.length() == item.size) {
          done += item.size ?? 0;
        } else {
          missing.add(item);
        }
      }

      final queue = Queue<({R2Object item, File part, int start})>();
      final left = <String, int>{};
      final wanted = <String>{};
      missing.sort((a, b) => (b.size ?? 0).compareTo(a.size ?? 0));
      for (final item in missing) {
        final part = File(
          '$folder/${item.key}.${item.etag?.replaceAll(RegExp(r'[^\w-]'), '')}-$block.part',
        );
        final marks = File('${part.path}.meta');
        wanted.addAll({part.path, marks.path});
        await part.parent.create(recursive: true);
        final kept = await part.exists() && await marks.exists()
            ? ((await marks.readAsString()).split('\n')..removeLast()).toSet()
            : const <String>{};
        left[item.key] = 0;
        for (var start = 0; start < (item.size ?? 0); start += block) {
          if (kept.contains('$start')) {
            done += min(block, item.size! - start);
          } else {
            queue.add((item: item, part: part, start: start));
            left[item.key] = left[item.key]! + 1;
          }
        }
        if (left[item.key] == 0) await finish(folder, item, part);
      }
      await for (final item in Directory(folder).list(recursive: true)) {
        final path = item.path.replaceAll(r'\', '/');
        if (item is File &&
            !wanted.contains(path) &&
            RegExp(r'\.(part|tmp|meta)$').hasMatch(path)) {
          await item.delete();
        }
      }
      notifyListeners();

      await Future.wait(
        List.generate(max(8, Platform.numberOfProcessors * 2), (_) async {
          while (queue.isNotEmpty && !halted) {
            final (:item, :part, :start) = queue.removeFirst();
            if (!await save(item, part, start)) return;
            left[item.key] = left[item.key]! - 1;
            if (left[item.key] == 0) await finish(folder, item, part);
          }
        }),
      );
      ready = !halted;
    } catch (error) {
      if (!halted) fail(error);
    } finally {
      client?.close(force: true);
      notifyListeners();
    }
  }

  Future<List<R2Object>> list() async {
    if (bucket.accountId.isEmpty) {
      throw const Refusal('This build was made without the keys to the map.');
    }
    final items = <R2Object>[];
    String? token;
    do {
      final page = await bucket.listObjects(
        bucket: 'zephyron',
        continuationToken: token,
      );
      final body = page.body;
      if (!page.isSuccessful || body == null) {
        final error = page.error;
        final code = error is R2ErrorResponse ? error.code : null;
        if (code == null) throw HttpException('$error');
        throw Refusal(
          page.statusCode == 403
              ? 'The map storage refused the key in this build ($code).'
              : 'The map storage could not answer ($code).',
        );
      }
      items.addAll(body.objects.where((item) => !item.key.endsWith('/')));
      token = body.isTruncated ? body.nextContinuationToken : null;
    } while (token != null && !halted);
    if (items.isEmpty && !halted) {
      throw const Refusal('The map storage is empty.');
    }
    return items;
  }

  Future<bool> save(R2Object item, File part, int start) async {
    final end = min(start + block, item.size!);
    RandomAccessFile? output;
    try {
      output = await part.open(mode: FileMode.append);
      await output.setPosition(start);

      var at = start;
      var misses = 0;
      while (at < end && !halted) {
        try {
          final request = await client!.getUrl(
            Uri.parse(
              (await bucket.presignedUrl(
                bucket: 'zephyron',
                key: item.key,
              )).url,
            ),
          );
          request.headers.set('range', 'bytes=$at-${end - 1}');
          if (item.etag != null) request.headers.set('if-match', item.etag!);
          final reply = await request.close().timeout(patience);
          if (reply.statusCode == 404 || reply.statusCode == 412) {
            throw const Refusal('The map changed meanwhile. Try again.');
          }
          if (reply.statusCode == 401 || reply.statusCode == 403) {
            throw Refusal(
              'The map storage refused a file (${reply.statusCode}).',
            );
          }
          if (reply.statusCode != 206) {
            throw HttpException('Answered with ${reply.statusCode}');
          }
          await for (final bytes in reply.timeout(patience)) {
            if (at + bytes.length > end) {
              throw const HttpException('Sent more than was asked for');
            }
            await output.writeFrom(bytes);
            at += bytes.length;
            done += bytes.length;
            misses = 0;
            if (DateTime.now().difference(told).inMilliseconds > 250) {
              told = DateTime.now();
              notifyListeners();
            }
          }
        } catch (error) {
          if (halted) return false;
          if (error is Refusal || error is FileSystemException) rethrow;
          misses += 1;
          if (misses > 6) rethrow;
          await output.setPosition(at);
          await Future.delayed(pause * min(30, 1 << misses));
        }
      }
      if (at < end) return false;
      await output.flush();
      await File(
        '${part.path}.meta',
      ).writeAsString('$start\n', mode: FileMode.append, flush: true);
      return true;
    } catch (error) {
      if (!halted) fail(error);
      return false;
    } finally {
      await output?.close();
    }
  }

  Future<void> finish(String folder, R2Object item, File part) async {
    if (!await part.exists()) await part.create();
    if (await part.length() != (item.size ?? 0)) {
      throw const FileSystemException('The file is not whole');
    }
    await part.rename('$folder/${item.key}');
    final marks = File('${part.path}.meta');
    if (await marks.exists()) await marks.delete();
  }

  void fail(Object error) {
    developer.log(
      'The map download stopped',
      name: 'Atlas.fail',
      level: 1000,
      error: error,
      stackTrace: StackTrace.current,
    );
    trouble = switch (error) {
      Refusal() => error.reason,
      FileSystemException(osError: OSError(errorCode: 28 || 112)) =>
        'This phone is full. The map needs ${size(whole - done)} more.',
      FileSystemException() => 'The map could not be saved on this phone.',
      _ =>
        'The connection to the map storage was lost. What arrived is kept, '
            'so trying again carries on from there.',
    };
    halted = true;
    client?.close(force: true);
  }
}
