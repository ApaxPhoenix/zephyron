import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:zephyron/models/person/enums.dart';
import 'package:zephyron/services/native/tor.dart';

class Web {
  static final HttpClient client = HttpClient()
    ..findProxy = ((_) => 'PROXY 127.0.0.1:${Tor.tunnel}')
    ..connectionTimeout = const Duration(seconds: 30)
    ..idleTimeout = const Duration(seconds: 20)
    ..userAgent = 'Mozilla/5.0';

  static final LinkedHashMap<String, Uint8List> memory = LinkedHashMap();
  static int held = 0;
  static const int budget = 24 * 1024 * 1024;

  static Future<Uint8List> fetch(
    Uri link, {
    int limit = 8 * 1024 * 1024,
  }) async {
    final key = link.toString();
    final match = memory.remove(key);
    if (match != null) {
      memory[key] = match;
      return match;
    }

    final reply = await (await client.getUrl(
      link,
    )).close().timeout(const Duration(seconds: 45));
    if (reply.statusCode != HttpStatus.ok) {
      await reply.drain<void>();
      throw HttpException('HTTP ${reply.statusCode}', uri: link);
    }

    final builder = BytesBuilder(copy: false);
    await for (final chunk in reply.timeout(const Duration(seconds: 45))) {
      builder.add(chunk);
      if (builder.length > limit) {
        throw HttpException('Response larger than $limit bytes', uri: link);
      }
    }
    final bytes = builder.takeBytes();

    memory[key] = bytes;
    held += bytes.length;
    while (held > budget && memory.isNotEmpty) {
      held -= memory.remove(memory.keys.first)!.length;
    }
    return bytes;
  }
}

class Gif {
  final String id;
  final String title;
  final Uri preview;
  final Uri full;
  final int width;
  final int height;

  const Gif({
    required this.id,
    required this.title,
    required this.preview,
    required this.full,
    required this.width,
    required this.height,
  });
}

class Giphy {
  static const String key = String.fromEnvironment('GIPHY_API_KEY');
  static const int page = 24;

  static bool get ready => key.isNotEmpty;

  static Future<List<Gif>> query(String text, int offset, Rating rating) async {
    if (!ready) throw StateError('GIPHY_API_KEY is not configured');
    final link = Uri.https(
      'api.giphy.com',
      text.isEmpty ? '/v1/gifs/trending' : '/v1/gifs/search',
      {
        'api_key': key,
        'limit': '$page',
        'offset': '$offset',
        'rating': rating.code,
        'bundle': 'messaging_non_clips',
        if (text.isNotEmpty) 'q': text,
      },
    );
    final bytes = await Web.fetch(link, limit: 2 * 1024 * 1024);
    Web.held -= Web.memory.remove(link.toString())?.length ?? 0;
    final body = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;

    final results = <Gif>[];
    for (final item in body['data'] as List<dynamic>? ?? const []) {
      final pictures = (item as Map<String, dynamic>)['images'];
      if (pictures is! Map<String, dynamic>) continue;
      final small = ['fixed_width_downsampled', 'fixed_width', 'preview_gif']
          .map((name) => pictures[name])
          .whereType<Map<String, dynamic>>()
          .where((value) => value['url'] is String);
      final big = ['downsized', 'fixed_height', 'original']
          .map((name) => pictures[name])
          .whereType<Map<String, dynamic>>()
          .where((value) => value['url'] is String);
      if (small.isEmpty || big.isEmpty) continue;
      results.add(
        Gif(
          id: item['id'] as String? ?? '',
          title: item['title'] as String? ?? '',
          preview: Uri.parse(small.first['url'] as String),
          full: Uri.parse(big.first['url'] as String),
          width: int.tryParse('${big.first['width']}') ?? 0,
          height: int.tryParse('${big.first['height']}') ?? 0,
        ),
      );
    }
    return results;
  }
}
