import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:record/record.dart';
import 'package:zephyron/models/chat/enums.dart';
import 'package:zephyron/models/person/enums.dart';
import 'package:zephyron/services/transport/enums.dart';
import 'package:zephyron/models/community/community.dart';
import 'package:zephyron/models/chat/message.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/transport/mesh.dart';
import 'package:zephyron/services/security/ratchet.dart';
import 'package:zephyron/services/media/sound.dart';

class Seat {
  DateTime seen;
  bool muted;
  double level = 0;

  Seat({required this.seen, this.muted = false});
}

class Ring {
  final String from;
  final String id;

  final Uint8List? secret;

  final String? community;
  final DateTime time;

  Ring({
    required this.from,
    required this.id,
    this.secret,
    this.community,
    DateTime? time,
  }) : time = time ?? DateTime.now();

  bool get direct => community == null;
}

class Stage extends ChangeNotifier {
  static final Stage instance = Stage._();

  Stage._();

  static const int rate = 8000;

  static const int frame = 1600;

  static const int seats = 6;

  static const int buffer = 2;

  static const int backlog = 8;

  static const Duration delay = Duration(seconds: 30);

  static Duration timeout = const Duration(seconds: 45);

  final Map<String, Map<String, Seat>> rooms = {};

  String? community;
  String? room;
  bool muted = false;
  double level = 0;
  int sequence = 0;

  String? peer;

  Uint8List? secret;

  bool outgoing = false;

  DateTime? began;

  DateTime? connected;

  String? closed;

  Ring? ringing;
  Timer? bell;
  Timer? wait;

  AudioRecorder? recorder;
  StreamSubscription<Uint8List>? recording;
  final BytesBuilder pending = BytesBuilder(copy: false);
  final Map<String, Queue<Int16List>> buffers = {};
  final Set<String> started = {};
  Timer? pulse;
  Timer? speaker;
  bool active = false;

  bool get joined => room != null;

  bool get direct => peer != null;

  Map<String, Seat> seated(String id) => rooms.putIfAbsent(id, () => {});

  List<String> get others {
    if (direct) return connected == null ? const [] : [peer!];
    final self = Courier.instance.self?.address;
    return [
      for (final entry in seated(room ?? '').entries)
        if (entry.key != self) entry.key,
    ];
  }

  static int shrink(int sample) {
    const offset = 0x84;
    const clip = 32635;
    var sign = 0;
    var value = sample;
    if (value < 0) {
      sign = 0x80;
      value = -value;
    }
    if (value > clip) value = clip;
    value += offset;
    var exponent = 7;
    for (var mask = 0x4000; (value & mask) == 0 && exponent > 0; mask >>= 1) {
      exponent -= 1;
    }
    return ~(sign | (exponent << 4) | ((value >> (exponent + 3)) & 0x0F)) &
        0xFF;
  }

  static int stretch(int byte) {
    final value = ~byte & 0xFF;
    final level =
        ((((value & 0x0F) << 3) + 0x84) << ((value >> 4) & 0x07)) - 0x84;
    return (value & 0x80) != 0 ? -level : level;
  }

  static Uint8List compress(Int16List samples) =>
      Uint8List.fromList([for (final sample in samples) shrink(sample)]);

  static double loudness(Int16List samples) {
    if (samples.isEmpty) return 0;
    var total = 0.0;
    for (final sample in samples) {
      total += sample * sample;
    }
    return ((sqrt(total / samples.length) / 32768) * 6).clamp(0.0, 1.0);
  }

  static Future<Uint8List> line(Uint8List secret, String call) =>
      Ratchet.derive(secret, data: 'zephyron/call:$call');

  static List<int> label(
    String community,
    String room,
    String from,
    int count,
  ) => utf8.encode('voice:$community:$room:$from:$count');

  static Future<Map<String, dynamic>> pack(
    Community community,
    String room,
    String from,
    int count,
    Int16List samples,
  ) async => {
    ...await seal(
      await Ratchet.derive(community.key, data: 'zephyron/voice:$room'),
      community.id,
      room,
      from,
      count,
      samples,
    ),
    'c': community.id,
  };

  static Future<Int16List?> unpack(
    Community community,
    String from,
    Map<String, dynamic> data,
  ) async {
    final room = data['r'];
    if (room is! String) return null;
    return unseal(
      await Ratchet.derive(community.key, data: 'zephyron/voice:$room'),
      community.id,
      from,
      data,
    );
  }

  static Future<Map<String, dynamic>> seal(
    Uint8List secret,
    String scope,
    String room,
    String from,
    int count,
    Int16List samples,
  ) async {
    final nonce = Ratchet.random(12);
    final box = await AesGcm.with256bits().encrypt(
      compress(samples),
      secretKey: SecretKey(secret),
      nonce: nonce,
      aad: label(scope, room, from, count),
    );
    return {
      'op': 'voice',
      'r': room,
      'q': count,
      'n': base64.encode(nonce),
      'd': base64.encode([...box.cipherText, ...box.mac.bytes]),
    };
  }

  static Future<Int16List?> unseal(
    Uint8List secret,
    String scope,
    String from,
    Map<String, dynamic> data,
  ) async {
    try {
      final room = data['r'] as String;
      final count = data['q'] as int;
      final sealed = base64.decode(data['d'] as String);
      if (sealed.length < 16 || sealed.length > frame + 16) return null;
      final clear = await AesGcm.with256bits().decrypt(
        SecretBox(
          sealed.sublist(0, sealed.length - 16),
          nonce: base64.decode(data['n'] as String),
          mac: Mac(sealed.sublist(sealed.length - 16)),
        ),
        secretKey: SecretKey(secret),
        aad: label(scope, room, from, count),
      );
      return Int16List.fromList([for (final byte in clear) stretch(byte)]);
    } catch (_) {
      return null;
    }
  }

  void announce(String state, {String? only}) {
    if (direct) {
      if (connected != null) {
        send(peer!, {'op': 'here', 'r': room, 'muted': muted});
      }
      return;
    }
    final group = Mesh.instance.communities[community];
    final here = room;
    if (group == null || here == null) return;
    final self = Courier.instance.self?.address;
    for (final peer
        in only != null
            ? [only]
            : state == 'here'
            ? others
            : Mesh.instance
                  .members(group.id)
                  .map((item) => item.address)
                  .where((address) => address != self)
                  .where(
                    (address) =>
                        Courier.instance.roster[address]?.blocked != true,
                  )
                  .take(24)
                  .toList()) {
      unawaited(
        Courier.instance
            .dial(peer)
            .then(
              (channel) => Mesh.instance.send(channel, peer, {
                'op': 'room',
                'c': group.id,
                'r': here,
                'state': state,
                'muted': muted,
              }),
              onError: (_) {},
            ),
      );
    }
  }

  Future<bool> join(Community group, String id) async {
    if (room == id) return true;
    if (joined) await leave();
    if (ringing?.id == id) silence();
    final self = Courier.instance.self?.address;
    if (seated(id).keys.where((address) => address != self).length >=
        seats - 1) {
      return false;
    }

    community = group.id;
    room = id;
    muted = false;
    sequence = 0;
    if (self != null) seated(id)[self] = Seat(seen: DateTime.now());
    announce('join');
    pulse = Timer.periodic(const Duration(seconds: 10), (_) => update());
    notifyListeners();
    await open();
    return true;
  }

  Future<void> leave() async {
    if (!joined) return;
    if (direct) return finish('ended');
    announce('leave');
    pulse?.cancel();
    pulse = null;
    await close();
    final self = Courier.instance.self?.address;
    if (self != null) rooms[room]?.remove(self);
    community = null;
    room = null;
    level = 0;
    buffers.clear();
    started.clear();
    notifyListeners();
  }

  void mute(bool value) {
    muted = value;
    final self = Courier.instance.self?.address;
    if (self != null) seated(room ?? '')[self]?.muted = value;
    announce('here');
    notifyListeners();
  }

  void update() {
    final now = DateTime.now();
    final self = Courier.instance.self?.address;
    if (direct) {
      final other = seated(room!)[peer];
      if (connected != null &&
          other != null &&
          now.difference(other.seen) > delay) {
        unawaited(finish('dropped', quiet: true));
        return;
      }
      seated(room!)[self ?? '']?.seen = now;
      announce('here');
      notifyListeners();
      return;
    }
    for (final chairs in rooms.values) {
      chairs.removeWhere(
        (address, seat) => address != self && now.difference(seat.seen) > delay,
      );
    }
    (self == null ? null : seated(room ?? '')[self])?.seen = now;
    announce('here');
    notifyListeners();
  }

  void send(String to, Map<String, dynamic> body) {
    final open = Courier.instance.channels[to];
    if (open != null && open.active) {
      (open.send(
        Courier.instance.seal(Signal.call, to, body: jsonEncode(body)),
      ));
      return;
    }
    unawaited(
      Courier.instance
          .dial(to)
          .then((Channel channel) {
            channel.send(
              Courier.instance.seal(Signal.call, to, body: jsonEncode(body)),
            );
          })
          .catchError((_) {}),
    );
  }

  Future<bool> connect(String to) async {
    final self = Courier.instance.self?.address;
    if (self == null || Courier.instance.roster[to]?.trusted != true) {
      return false;
    }
    if (joined) await leave();
    final id = Courier.token();
    final key = Ratchet.random(32);
    community = null;
    room = id;
    peer = to;
    secret = key;
    outgoing = true;
    began = DateTime.now();
    connected = null;
    closed = null;
    muted = false;
    sequence = 0;
    seated(id)[self] = Seat(seen: DateTime.now());
    notifyListeners();
    try {
      final open = Courier.instance.channels[to];
      if (open != null &&
          DateTime.now().difference(open.heard) > const Duration(seconds: 10)) {
        await Courier.instance.ping(to, limit: const Duration(seconds: 8));
      }
      final channel = await Courier.instance.dial(to);
      final sealed = await Courier.instance.whisper(
        to,
        channel,
        utf8.encode(jsonEncode({'call': id, 'key': base64.encode(key)})),
      );
      if (room != id) return false;
      channel.send(
        Courier.instance.seal(
          Signal.call,
          to,
          body: jsonEncode({'op': 'ring', 'r': id, 'k': sealed}),
        ),
      );
    } catch (error) {
      developer.log(
        'Could not ring a trustee',
        name: 'Stage.dial',
        level: 800,
        error: error,
      );
      if (room == id) await finish('unreachable', quiet: true);
      return false;
    }
    wait = Timer(timeout, () {
      if (room == id && connected == null) unawaited(finish('unanswered'));
    });
    pulse = Timer.periodic(const Duration(seconds: 10), (_) => update());
    return true;
  }

  Future<bool> accept() async {
    final call = ringing;
    if (call == null) return false;
    silence();
    if (!call.direct) {
      final group = Mesh.instance.communities[call.community];
      notifyListeners();
      return group != null && await join(group, call.id);
    }
    if (joined) await leave();
    final now = DateTime.now();
    final self = Courier.instance.self?.address;
    community = null;
    room = call.id;
    peer = call.from;
    secret = call.secret;
    outgoing = false;
    began = call.time;
    connected = now;
    closed = null;
    muted = false;
    sequence = 0;
    if (self != null) seated(call.id)[self] = Seat(seen: now);
    seated(call.id)[call.from] = Seat(seen: now);
    send(call.from, {'op': 'answer', 'r': call.id});
    pulse = Timer.periodic(const Duration(seconds: 10), (_) => update());
    notifyListeners();
    await open();
    return true;
  }

  Future<void> decline() async {
    final call = ringing;
    if (call == null) return;
    silence();
    if (call.direct) {
      send(call.from, {'op': 'hangup', 'r': call.id});
      await record(call.from, mine: false, at: call.time, missed: true);
    }
    notifyListeners();
  }

  void silence() {
    ringing = null;
    bell?.cancel();
    bell = null;
  }

  Future<void> finish(String reason, {bool quiet = false}) async {
    final to = peer;
    final id = room;
    if (to == null || id == null) return;
    if (!quiet) send(to, {'op': 'hangup', 'r': id});
    wait?.cancel();
    wait = null;
    pulse?.cancel();
    pulse = null;
    final spoken = connected == null
        ? null
        : DateTime.now().difference(connected!);
    final mine = outgoing;
    final at = began ?? DateTime.now();
    community = null;
    room = null;
    peer = null;
    secret = null;
    connected = null;
    began = null;
    outgoing = false;
    closed = reason;
    rooms.remove(id);
    level = 0;
    buffers.clear();
    started.clear();
    notifyListeners();
    await close();
    await record(
      to,
      mine: mine,
      at: at,
      spoken: spoken,
      missed: spoken == null,
    );
  }

  Future<void> record(
    String peer, {
    required bool mine,
    required DateTime at,
    Duration? spoken,
    bool missed = false,
  }) async {
    try {
      await Courier.instance.queue(
        Message(
          id: Courier.token(),
          peer: peer,
          mine: mine,
          kind: Kind.call,
          text: '',
          time: at,
          status: !mine && missed ? Status.delivered : Status.read,
          meta: {
            'duration': spoken?.inMilliseconds ?? 0,
            if (missed) 'missed': true,
          },
        ),
      );
    } catch (error) {
      developer.log(
        'Could not note a call in the chat',
        name: 'Stage.record',
        level: 800,
        error: error,
      );
    }
  }

  Future<void> open() async {
    try {
      active = await Sound.open(rate);
      speaker?.cancel();
      speaker = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (!active) return;
        Sound.feed(mix());
      });
    } catch (error) {
      developer.log(
        'Voice playback is unavailable on this device',
        name: 'Stage.open',
        level: 900,
        error: error,
      );
    }
    try {
      final created = AudioRecorder();
      if (!await created.hasPermission()) {
        await created.dispose();
        muted = true;
        notifyListeners();
        return;
      }
      final stream = await created.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: rate,
          numChannels: 1,
          echoCancel: true,
          noiseSuppress: true,
          autoGain: true,
        ),
      );
      recorder = created;
      recording = stream.listen((Uint8List chunk) {
        pending.add(chunk);
        while (pending.length >= frame * 2) {
          final bytes = pending.takeBytes();
          final packet = Int16List.view(
            Uint8List.fromList(bytes.sublist(0, frame * 2)).buffer,
          );
          if (bytes.length > frame * 2) pending.add(bytes.sublist(frame * 2));
          level = loudness(packet);
          final self = Courier.instance.self?.address;
          if (self != null) seated(room ?? '')[self]?.level = muted ? 0 : level;
          if (!muted) unawaited(broadcast(packet));
        }
        notifyListeners();
      });
    } catch (error) {
      developer.log(
        'Voice capture is unavailable on this device',
        name: 'Stage.open',
        level: 900,
        error: error,
      );
      muted = true;
      notifyListeners();
    }
  }

  Future<void> close() async {
    await recording?.cancel();
    recording = null;
    try {
      await recorder?.stop();
      await recorder?.dispose();
    } catch (_) {}
    recorder = null;
    pending.clear();
    speaker?.cancel();
    speaker = null;
    if (active) {
      active = false;
      await Sound.close();
    }
  }

  Future<void> broadcast(Int16List frame) async {
    final here = room;
    final self = Courier.instance.self?.address;
    if (here == null || self == null) return;
    if (direct) {
      final to = peer!;
      if (connected == null) return;
      final data = await seal(
        await line(secret!, here),
        'direct',
        here,
        self,
        sequence++,
        frame,
      );
      if (peer == to) send(to, data);
      return;
    }
    final group = Mesh.instance.communities[community];
    if (group == null) return;
    final data = await pack(group, here, self, sequence++, frame);
    for (final peer in others.take(seats - 1)) {
      final channel = Courier.instance.channels[peer];
      if (channel != null && channel.active) {
        Mesh.instance.send(channel, peer, data);
      } else {
        unawaited(
          Courier.instance
              .dial(peer)
              .then((open) => Mesh.instance.send(open, peer, data))
              .catchError((_) {}),
        );
      }
    }
  }

  Int16List mix() {
    final output = Int32List(frame);
    for (final entry in buffers.entries) {
      final queue = entry.value;
      if (!started.contains(entry.key)) {
        if (queue.length < buffer) continue;
        started.add(entry.key);
      }
      if (queue.isEmpty) {
        started.remove(entry.key);
        continue;
      }
      final packet = queue.removeFirst();
      for (var index = 0; index < frame && index < packet.length; index++) {
        output[index] += packet[index];
      }
    }
    return Int16List.fromList([
      for (final sample in output) sample.clamp(-32768, 32767),
    ]);
  }

  Future<void> receive(
    String from,
    Channel channel,
    Community group,
    Map<String, dynamic> data,
  ) async {
    final id = data['r'];
    if (id is! String || !Mesh.instance.member(group.id, from)) return;
    final now = DateTime.now();
    final self = Courier.instance.self?.address;
    switch (data['op']) {
      case 'room':
        final state = data['state'];
        final chairs = seated(id);
        if (state == 'leave') {
          chairs.remove(from);
          buffers.remove(from);
          if (ringing?.id == id &&
              !chairs.keys.any((address) => address != self)) {
            silence();
          }
        } else {
          final first = !chairs.keys.any(
            (address) => address != self && address != from,
          );
          final seat = chairs[from] ??= Seat(seen: now);
          seat
            ..seen = now
            ..muted = data['muted'] == true;
          if (state == 'join' && room == id) announce('here', only: from);
          if (state == 'join' &&
              first &&
              group.group &&
              !group.muted &&
              id == group.general &&
              room != id &&
              ringing == null &&
              (switch (Courier.instance.me.availability) {
                Availability.busy || Availability.invisible => false,
                _ => true,
              })) {
            ringing = Ring(from: from, id: id, community: group.id);
            bell?.cancel();
            bell = Timer(timeout, () {
              if (ringing?.id != id) return;
              silence();
              notifyListeners();
            });
          }
        }
        notifyListeners();
      case 'voice':
        if (room != id || group.id != community) return;
        final samples = await unpack(group, from, data);
        if (samples == null) return;

        final now = DateTime.now();
        final seat = seated(id)[from] ??= Seat(seen: now);
        seat
          ..seen = now
          ..level = loudness(samples);
        final queue = buffers.putIfAbsent(from, Queue.new);
        queue.add(samples);
        while (queue.length > backlog) {
          queue.removeFirst();
        }
        notifyListeners();
    }
  }

  Future<void> call(String from, Channel channel, String body) async {
    final data = jsonDecode(body);
    if (data is! Map<String, dynamic>) return;
    final id = data['r'];
    if (id is! String) return;
    final now = DateTime.now();
    switch (data['op']) {
      case 'ring':
        if (Courier.instance.roster[from]?.trusted != true) return;
        final sealed = data['k'];
        if (sealed is! String) return;
        final inner = await Courier.instance.show(from, channel, sealed);
        if (inner == null) return;
        final input = jsonDecode(inner) as Map;
        final key = base64.decode(input['key'] as String);
        if (key.length != 32 || input['call'] != id) return;
        if (joined ||
            ringing != null ||
            !(switch (Courier.instance.me.availability) {
              Availability.busy || Availability.invisible => false,
              _ => true,
            })) {
          if (Courier.instance.me.availability != Availability.invisible) {
            channel.send(
              Courier.instance.seal(
                Signal.call,
                from,
                body: jsonEncode({'op': 'busy', 'r': id}),
              ),
            );
          }
          await record(from, mine: false, at: now, missed: true);
          return;
        }
        ringing = Ring(from: from, id: id, secret: key, time: now);
        bell?.cancel();
        bell = Timer(timeout, () {
          if (ringing?.id != id) return;
          silence();
          unawaited(record(from, mine: false, at: now, missed: true));
          notifyListeners();
        });
        notifyListeners();
      case 'answer':
        if (from != peer || id != room || connected != null) return;
        wait?.cancel();
        wait = null;
        connected = now;
        seated(id)[from] = Seat(seen: now);
        notifyListeners();
        await open();
      case 'here':
        if (from != peer || id != room) return;
        final seat = seated(id)[from] ??= Seat(seen: now);
        seat
          ..seen = now
          ..muted = data['muted'] == true;
        notifyListeners();
      case 'busy':
        if (from == peer && id == room && connected == null) {
          await finish('busy', quiet: true);
        }
      case 'hangup':
        final call = ringing;
        if (call != null && call.id == id && call.from == from) {
          silence();
          await record(from, mine: false, at: call.time, missed: true);
          notifyListeners();
        } else if (from == peer && id == room) {
          await finish(connected == null ? 'declined' : 'ended', quiet: true);
        }
      case 'voice':
        final key = secret;
        if (from != peer || id != room || connected == null || key == null) {
          return;
        }
        final samples = await unseal(await line(key, id), 'direct', from, data);
        if (samples == null) return;

        final now = DateTime.now();
        final seat = seated(id)[from] ??= Seat(seen: now);
        seat
          ..seen = now
          ..level = loudness(samples);
        final queue = buffers.putIfAbsent(from, Queue.new);
        queue.add(samples);
        while (queue.length > backlog) {
          queue.removeFirst();
        }
        notifyListeners();
    }
  }

  void reset() {
    pulse?.cancel();
    pulse = null;
    wait?.cancel();
    wait = null;
    silence();
    unawaited(close());
    rooms.clear();
    buffers.clear();
    started.clear();
    community = null;
    room = null;
    peer = null;
    secret = null;
    connected = null;
    began = null;
    closed = null;
    outgoing = false;
  }
}
