import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:zephyron/models/place/station.dart';

class Lora extends ChangeNotifier {
  Lora._();

  static final Lora instance = Lora._();

  static const limit = 200;
  static const reach = 3;

  String host = Platform.isAndroid ? '10.0.2.2' : '127.0.0.1';
  int port = 7878;

  Socket? socket;
  bool linked = false;
  bool online = false;
  bool resting = false;
  Map<String, String> specs = {};
  final Map<String, Station> stations = {};
  final List<
    ({String origin, String text, DateTime time, bool mine, bool failed})
  >
  posts = [];

  final Set<String> heard = {};
  int serial = Random().nextInt(1 << 30);
  String id = Random().nextInt(1 << 32).toRadixString(16).padLeft(8, '0');
  Completer<String>? pending;
  Future<void> turn = Future.value();
  Timer? beat;
  Timer? retry;
  AppLifecycleListener? life;

  Future<void> start() async {
    if (kReleaseMode || beat != null) return;
    beat = Timer.periodic(const Duration(seconds: 30), (_) async {
      if (online) await announce();
      notifyListeners();
    });
    life = AppLifecycleListener(
      onHide: () async {
        resting = true;
        if (online) await announce();
      },
      onShow: () async {
        resting = false;
        if (online) await announce();
      },
    );
    await connect();
  }

  Future<void> stop() async {
    beat?.cancel();
    beat = null;
    retry?.cancel();
    life?.dispose();
    life = null;
    socket?.destroy();
    socket = null;
    linked = false;
    online = false;
    specs = {};
    stations.clear();
    posts.clear();
    heard.clear();
    notifyListeners();
  }

  Future<void> connect() async {
    retry?.cancel();
    try {
      final opened = await Socket.connect(
        host,
        port,
        timeout: const Duration(seconds: 3),
      );
      socket = opened;
      linked = true;
      notifyListeners();
      final buffer = <int>[];
      opened.listen(
        (Uint8List bytes) {
          buffer.addAll(bytes);
          for (var end = buffer.indexOf(10); end >= 0;) {
            receive(
              utf8.decode(buffer.sublist(0, end), allowMalformed: true).trim(),
            );
            buffer.removeRange(0, end + 1);
            end = buffer.indexOf(10);
          }
          if (buffer.length > 1024) buffer.clear();
        },
        onDone: () => drop(opened),
        onError: (Object error) => drop(opened),
        cancelOnError: true,
      );
      await check();
    } catch (error) {
      developer.log('LoRa bridge unreachable', name: 'Lora', error: error);
      wait();
    }
  }

  void drop(Socket opened) {
    if (socket != opened) return;
    opened.destroy();
    socket = null;
    linked = false;
    online = false;
    notifyListeners();
    wait();
  }

  void wait() {
    if (beat == null) return;
    retry?.cancel();
    retry = Timer(const Duration(seconds: 5), () async {
      socket == null ? await connect() : await check();
    });
  }

  Future<void> check() async {
    if (await write('AT') != '+OK') {
      wait();
      return;
    }
    final found = <String, String>{};
    for (final key in [
      'UID',
      'VER',
      'ADDRESS',
      'NETWORKID',
      'BAND',
      'PARAMETER',
      'CRFOP',
    ]) {
      final reply = await write('AT+$key?');
      if (reply.startsWith('+$key=')) {
        found[key] = reply.substring(key.length + 2);
      }
    }
    specs = found;
    final unique = found['UID'];
    if (unique != null && unique.length >= 8) {
      id = unique.substring(unique.length - 8).toUpperCase();
    }
    online = true;
    notifyListeners();
    await announce();
  }

  Future<String> write(String command) {
    final result = turn.then((_) async {
      final current = socket;
      if (current == null) return '';
      final waiting = pending = Completer<String>();
      current.add(utf8.encode('$command\r\n'));
      try {
        return await waiting.future.timeout(const Duration(seconds: 6));
      } on TimeoutException {
        return '';
      } finally {
        pending = null;
      }
    });
    turn = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<bool> transmit(String kind, String key, int hops, String text) async {
    final packet = 'Z1|$kind|$key|$hops|$text';
    return await write('AT+SEND=0,${utf8.encode(packet).length},$packet') ==
        '+OK';
  }

  Future<void> announce() async {
    await transmit(resting ? 'sleep' : 'hello', '$id|${serial++}', reach, '');
  }

  Future<bool> send(String text) async {
    final clean = text.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
    if (!online || clean.isEmpty || utf8.encode(clean).length > limit) {
      return false;
    }
    final number = serial++;
    heard.add('$id|$number');
    final sent = await transmit('say', '$id|$number', reach, clean);
    posts.add((
      origin: id,
      text: clean,
      time: DateTime.now(),
      mine: true,
      failed: !sent,
    ));
    notifyListeners();
    return sent;
  }

  void receive(String line) {
    if (line.isEmpty || line == '+READY') return;
    if (!line.startsWith('+RCV=')) {
      if (pending?.isCompleted == false) pending!.complete(line);
      return;
    }
    final head = RegExp(r'^\+RCV=\d+,\d+,').firstMatch(line);
    final tail = RegExp(r',(-?\d+),(-?\d+)$').firstMatch(line);
    if (head == null || tail == null || tail.start < head.end) return;
    final parts = line.substring(head.end, tail.start).split('|');
    if (parts.length < 6 || parts[0] != 'Z1') return;
    final [_, kind, origin, number, count, ...rest] = parts;
    final hops = int.tryParse(count);
    if (hops == null || hops < 0 || hops > reach || origin == id) return;
    if (!heard.add('$origin|$number')) return;
    if (heard.length > 500) heard.remove(heard.first);
    stations[origin] = Station(
      id: origin,
      rssi: int.parse(tail[1]!),
      snr: int.parse(tail[2]!),
      hops: reach - hops,
      asleep: kind == 'sleep',
      seen: DateTime.now(),
    );
    if (stations.length > 100) stations.remove(stations.keys.first);
    if (kind == 'say') {
      posts.add((
        origin: origin,
        text: rest.join('|'),
        time: DateTime.now(),
        mine: false,
        failed: false,
      ));
      if (posts.length > 200) posts.removeAt(0);
    }
    notifyListeners();
    if (hops > 0) {
      Timer(Duration(milliseconds: 200 + Random().nextInt(1300)), () async {
        await transmit(kind, '$origin|$number', hops - 1, rest.join('|'));
      });
    }
  }
}
