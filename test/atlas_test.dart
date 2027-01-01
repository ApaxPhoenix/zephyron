import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:cloudflare/cloudflare.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:zephyron/app/network/middleware/page.dart';
import 'package:zephyron/services/transport/atlas.dart';
import 'support.dart';

class Shelter extends Paths {
  @override
  Future<String?> getApplicationDocumentsPath() async => root;
}

void main() {
  final tiles = pattern(9 * 1024 * 1024 + 123);
  final files = {
    'tiles/protomaps.pmtiles': tiles,
    'styles/light.json': pattern(900),
    'fonts/Noto Sans/0-255.pbf': pattern(70000),
  };
  late HttpServer server;
  late Shelter shelter;
  late List<int> starts;
  late int open;
  late int most;
  late int cuts;
  late bool refuse;
  late Duration drip;

  setUp(() async {
    HttpOverrides.global = null;
    shelter = Shelter();
    PathProviderPlatform.instance = shelter;
    Atlas.pause = const Duration(milliseconds: 1);
    Atlas.block = 1024 * 1024;
    Atlas.patience = const Duration(seconds: 5);
    starts = [];
    open = 0;
    most = 0;
    cuts = 0;
    refuse = false;
    drip = Duration.zero;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final reply = request.response;
      try {
        if (refuse) {
          reply.statusCode = 403;
          reply.write(
            '<?xml version="1.0"?><Error><Code>SignatureDoesNotMatch</Code>'
            '<Message>No</Message></Error>',
          );
          await reply.close();
          return;
        }
        if (request.uri.queryParameters.containsKey('list-type')) {
          reply.headers.contentType = ContentType('application', 'xml');
          reply.write(
            '<?xml version="1.0"?><ListBucketResult><Name>zephyron</Name>'
            '<IsTruncated>false</IsTruncated>'
            '${files.entries.map((item) => '<Contents><Key>${item.key}</Key><Size>${item.value.length}</Size><ETag>&quot;${item.value.length}ab&quot;</ETag></Contents>').join()}'
            '</ListBucketResult>',
          );
          await reply.close();
          return;
        }
        final key = request.uri.pathSegments.skip(1).join('/');
        final body = files[key]!;
        final range = RegExp(
          r'bytes=(\d+)-(\d+)',
        ).firstMatch(request.headers.value('range')!)!;
        final from = int.parse(range.group(1)!);
        final to = int.parse(range.group(2)!) + 1;
        if (key.endsWith('.pmtiles')) starts.add(from);
        reply.statusCode = 206;
        reply.contentLength = to - from;
        open += 1;
        if (open > most) most = open;
        final cut = key.endsWith('.pmtiles') && cuts > 0;
        if (cut) cuts -= 1;
        final end = cut ? from + (to - from) ~/ 2 : to;
        for (var at = from; at < end; at += 65536) {
          reply.add(
            Uint8List.sublistView(
              body,
              at,
              at + 65536 > end ? end : at + 65536,
            ),
          );
          await reply.flush();
          if (drip > Duration.zero) await Future<void>.delayed(drip);
        }
        open -= 1;
        if (cut) {
          (await reply.detachSocket(writeHeaders: false)).destroy();
          return;
        }
        await reply.close();
      } catch (_) {}
    });
  });

  tearDown(() async {
    await server.close(force: true);
    Directory(shelter.root).deleteSync(recursive: true);
  });

  Atlas make() => Atlas(
    R2API(
      accountId: 'test',
      credentials: const R2Credentials(
        accessKeyId: 'test',
        secretAccessKey: 'test',
      ),
      s3ApiUrl: 'http://127.0.0.1:${server.port}',
    ),
  );

  void arrived() {
    for (final item in files.entries) {
      expect(
        File('${shelter.root}/${item.key}').readAsBytesSync(),
        item.value,
        reason: item.key,
      );
    }
    expect(
      Directory(shelter.root)
          .listSync(recursive: true)
          .where(
            (item) =>
                item.path.endsWith('.part') || item.path.endsWith('.meta'),
          ),
      isEmpty,
    );
  }

  test('every file arrives whole', () async {
    final atlas = make();
    await atlas.fetch();
    expect(atlas.trouble, isNull);
    expect(atlas.ready, isTrue);
    expect(atlas.done, atlas.whole);
    arrived();
  });

  test('a lost connection carries on where it broke', () async {
    cuts = 2;
    final atlas = make();
    await atlas.fetch();
    expect(atlas.trouble, isNull);
    expect(starts, hasLength(12));
    expect(starts.where((at) => at % Atlas.block != 0), hasLength(2));
    arrived();
  });

  test('one large file is fetched in several pieces at once', () async {
    drip = const Duration(milliseconds: 4);
    final atlas = make();
    await atlas.fetch();
    expect(atlas.trouble, isNull);
    expect(most, greaterThanOrEqualTo(4));
    arrived();
  });

  test('a half-written note of finished pieces is not believed', () async {
    drip = const Duration(milliseconds: 4);
    final first = make();
    unawaited(first.fetch());
    await until(() => first.done > 5 * 1024 * 1024);
    await first.stop();
    final note = Directory(shelter.root)
        .listSync(recursive: true)
        .whereType<File>()
        .singleWhere((item) => item.path.endsWith('.meta'));
    note.writeAsStringSync('${8 * 1024 * 1024}', mode: FileMode.append);
    drip = Duration.zero;
    await make().fetch();
    arrived();
  });

  test('stopping keeps what arrived for the next time', () async {
    drip = const Duration(milliseconds: 4);
    final first = make();
    unawaited(first.fetch());
    await until(() => first.done > 5 * 1024 * 1024);
    await first.stop();
    expect(first.ready, isFalse);
    expect(first.trouble, isNull);

    drip = Duration.zero;
    starts.clear();
    final next = make();
    await next.fetch();
    expect(starts.length, lessThan(10));
    expect(next.done, next.whole);
    arrived();
  });

  test('files that are already here are left alone', () async {
    await make().fetch();
    starts.clear();
    final again = make();
    await again.fetch();
    expect(starts, isEmpty);
    expect(again.ready, isTrue);
  });

  test('a refused key is named', () async {
    refuse = true;
    final atlas = make();
    await atlas.fetch();
    expect(atlas.ready, isFalse);
    expect(atlas.trouble, contains('SignatureDoesNotMatch'));
  });

  test('a build without keys says so', () async {
    final atlas = Atlas.instance;
    await atlas.fetch();
    expect(atlas.trouble, contains('without the keys'));
  });

  testWidgets('the page shows the reason and offers another try', (
    tester,
  ) async {
    pictures();
    await tester.pumpWidget(
      MaterialApp(home: Middleware(atlas: Atlas.instance)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('without the keys'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });
}
