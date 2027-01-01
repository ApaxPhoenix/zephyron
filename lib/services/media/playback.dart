import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class Playback extends ChangeNotifier {
  static const MethodChannel link = MethodChannel('playback');
  static final Map<int, Playback> live = {};
  static int counter = 0;
  static bool active = false;

  final int id;
  Duration duration = Duration.zero;
  Duration position = Duration.zero;
  bool playing = false;
  bool closed = false;

  int? texture;
  int width = 0;
  int height = 0;

  int rotation = 0;
  Timer? ticker;

  Playback._(this.id);

  double get aspect {
    if (width <= 0 || height <= 0) return 16 / 9;
    final ratio = width / height;
    return rotation % 180 == 0 ? ratio : 1 / ratio;
  }

  static Future<Playback> open(String path, {bool video = false}) async {
    if (!active) {
      active = true;
      link.setMethodCallHandler((call) async {
        if (call.method != 'done') return;
        final done = live[(call.arguments as Map)['id']];
        if (done == null) return;
        done.playing = false;
        done.ticker?.cancel();
        done.ticker = null;
        done.position = Duration.zero;
        done.notifyListeners();
      });
    }
    final player = Playback._(counter++);
    live[player.id] = player;
    try {
      final detail = await link.invokeMapMethod<String, Object?>('open', {
        'id': player.id,
        'path': path,
        'video': video,
      });
      player
        ..duration = Duration(
          milliseconds: (detail?['duration'] as num?)?.toInt() ?? 0,
        )
        ..width = (detail?['width'] as num?)?.toInt() ?? 0
        ..height = (detail?['height'] as num?)?.toInt() ?? 0
        ..rotation = (detail?['rotation'] as num?)?.toInt() ?? 0
        ..texture = (detail?['texture'] as num?)?.toInt();
      return player;
    } catch (_) {
      live.remove(player.id);
      rethrow;
    }
  }

  Future<void> play() async {
    if (closed) return;
    await link.invokeMethod<void>('play', {'id': id});
    playing = true;
    ticker ??= Timer.periodic(const Duration(milliseconds: 200), (_) => poll());
    notifyListeners();
  }

  Future<void> pause() async {
    if (closed) return;
    await link.invokeMethod<void>('pause', {'id': id});
    playing = false;
    ticker?.cancel();
    ticker = null;
    await poll();
  }

  Future<void> seek(Duration to) async {
    if (closed) return;
    await link.invokeMethod<void>('seek', {'id': id, 'at': to.inMilliseconds});
    position = to;
    notifyListeners();
  }

  Future<void> poll() async {
    if (closed) return;
    final at = await link.invokeMethod<int>('position', {'id': id});
    if (at == null || closed) return;
    position = Duration(milliseconds: at);
    notifyListeners();
  }

  Future<void> close() async {
    if (closed) return;
    closed = true;
    ticker?.cancel();
    ticker = null;
    live.remove(id);
    dispose();
    try {
      await link.invokeMethod<void>('close', {'id': id});
    } catch (_) {}
  }
}
