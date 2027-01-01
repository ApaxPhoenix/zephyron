import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as hashing;
import 'package:ed25519_edwards/ed25519_edwards.dart' as ed25519;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:zephyron/models/chat/enums.dart';
import 'package:zephyron/models/person/enums.dart';
import 'package:zephyron/services/transport/enums.dart';
import 'package:zephyron/models/person/identity.dart';
import 'package:zephyron/models/chat/message.dart';
import 'package:zephyron/models/person/profile.dart';
import 'package:zephyron/models/person/trustee.dart';
import 'package:zephyron/services/security/locker.dart';
import 'package:zephyron/services/transport/catalog.dart';
import 'package:zephyron/services/transport/alerts.dart';
import 'package:zephyron/services/security/keeper.dart';
import 'package:zephyron/services/transport/mesh.dart';
import 'package:zephyron/services/security/ratchet.dart';
import 'package:zephyron/services/security/shield.dart';
import 'package:zephyron/services/media/stage.dart';
import 'package:zephyron/services/media/still.dart';
import 'package:zephyron/services/store/ledger.dart';
import 'package:zephyron/services/store/session.dart';
import 'package:zephyron/services/native/tor.dart';

class Presence {
  DateTime? seen;
  DateTime? typing;
  DateTime? checked;
  int? latency;
  int misses = 0;

  bool get online =>
      seen != null && DateTime.now().difference(seen!) < Courier.horizon;

  bool get composing => typing != null && DateTime.now().isBefore(typing!);
}

class Channel {
  final Socket? socket;
  final bool incoming;
  final DateTime opened = DateTime.now();
  String? peer;
  DateTime used = DateTime.now();
  int sent = 0;
  int received = 0;
  StreamSubscription<Uint8List>? subscription;
  Future<bool> pipe = Future.value(true);
  Future<void> inbox = Future.value();
  bool active = true;
  bool greeted = false;
  DateTime heard = DateTime.now();
  final Completer<void> gone = Completer<void>();

  Channel(Socket this.socket, {this.peer, this.incoming = false});

  Channel.detached() : socket = null, incoming = true {
    active = false;
  }

  Future<bool> send(Map<String, dynamic> frame) {
    if (!active) return Future.value(false);
    final line = '${jsonEncode(frame)}\n';
    used = DateTime.now();
    sent += line.length;
    return pipe = pipe.then((_) async {
      if (!active) return false;
      try {
        socket!.write(line);
        await socket!.flush();
        return true;
      } catch (_) {
        close();
        return false;
      }
    });
  }

  void close() {
    if (!active) return;
    active = false;
    gone.complete();
    subscription?.cancel();
    socket?.destroy();
  }
}

class Transfer {
  final String id;
  final String peer;
  final Channel channel;
  final Kind kind;
  final String text;
  final String name;
  final String mime;
  final String checksum;
  final int size;
  final int width;
  final int height;
  final int time;
  final int fuse;
  final int duration;

  final String? thumb;

  final Uint8List key;
  final BytesBuilder buffer = BytesBuilder(copy: false);
  int next = 0;

  Transfer({
    required this.id,
    required this.peer,
    required this.channel,
    required this.kind,
    required this.text,
    required this.name,
    required this.mime,
    required this.checksum,
    required this.size,
    required this.width,
    required this.height,
    required this.time,
    required this.key,
    this.fuse = 0,
    this.duration = 0,
    this.thumb,
  });

  double get progress => size == 0 ? 0 : buffer.length / size;
}

class Courier extends ChangeNotifier {
  static final Courier instance = Courier._();

  Courier._();

  static const int port = 8080;
  static const int limit = 4096;
  static const int line = 512 * 1024;
  static const int slice = 48 * 1024;
  static const int portrait = 256 * 1024;

  static const int banner = 360 * 1024;
  static const String protocol = 'zephyron/1';
  static const Duration horizon = Duration(seconds: 90);
  static const Duration interval = Duration(minutes: 5);

  static Duration Function() jitter = natural;

  static Duration natural() =>
      Duration(milliseconds: 150 + Random.secure().nextInt(1050));

  static Future<void> wait() async {
    final pause = jitter();
    if (pause > Duration.zero) await Future<void>.delayed(pause);
  }

  final ValueNotifier<Reach> reach = ValueNotifier<Reach>(Reach.offline);
  final ValueNotifier<ThemeMode> theme = ValueNotifier<ThemeMode>(
    ThemeMode.system,
  );

  final ValueNotifier<bool> shielded = ValueNotifier<bool>(true);
  final StreamController<Message> arrivals =
      StreamController<Message>.broadcast();

  Identity? self;
  ed25519.PrivateKey? secret;

  String? kept;
  ServerSocket? server;
  Timer? pulse;
  Timer? timer;
  Timer? scout;
  Set<String>? route;
  bool moved = false;
  bool lost = false;
  bool watching = false;
  bool checking = false;
  int missed = 0;
  DateTime? updated;
  DateTime? renewed;
  DateTime? verified;
  String? focus;
  int generation = 0;
  Profile me = Profile();
  Preferences preferences = Preferences();

  final Map<String, Trustee> roster = {};
  final Map<String, List<Message>> threads = {};
  final Map<String, Presence> presence = {};
  final Map<String, Channel> channels = {};
  final Map<String, Completer<Channel>> dialing = {};
  final Map<String, Completer<void>> waiting = {};

  final Map<String, Completer<void>> pairing = {};

  final Map<String, DateTime> restored = {};

  final Set<String> entrusted = {};

  final Map<String, DateTime> forwarded = {};

  static const Duration keep = Duration(days: 7);
  final Map<String, Transfer> transfers = {};
  final Map<String, double> progress = {};
  final Map<String, DateTime> noted = {};
  final Set<String> flushing = {};
  final Set<Channel> live = {};

  bool get invisible => me.availability == Availability.invisible;

  Future<void> start(Identity identity) async {
    if (self?.address == identity.address) return;
    await stop(keep: kept == identity.address);

    final epoch = ++generation;
    self = identity;
    secret = ed25519.PrivateKey(decode(identity.private));
    kept = null;

    try {
      await Ledger.check();
      final peers = await Ledger.trustees();
      final history = await Ledger.everything();
      final saved = await Ledger.read('profile');
      final chosen = await Ledger.read('preferences');
      if (epoch != generation) return;

      final profile = saved == null ? Profile() : Profile.fromJson(saved);
      if (profile.name.isEmpty) profile.name = Session.profile ?? '';
      if (profile.revision == 0) profile.revision = 1;
      me = profile;
      preferences = chosen == null
          ? Preferences()
          : Preferences.fromJson(chosen);
      theme.value = preferences.theme;
      shielded.value = preferences.shield;
      unawaited(Shield.apply(preferences.shield));

      roster
        ..clear()
        ..addEntries(peers.map((item) => MapEntry(item.address, item)));
      threads.clear();
      for (final message in history) {
        threads.putIfAbsent(message.peer, () => []).add(message);
      }
      await Mesh.instance.start();
      await Catalog.instance.start();
      await Keeper.instance.load();
      notifyListeners();
      await resume();
    } catch (error) {
      developer.log(
        'Failed to hydrate trustees, profile and history from identity store',
        name: 'Courier.start',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
    }

    if (server == null) await listen(epoch);
    if (epoch != generation) return;

    unawaited(connect(epoch));
    pulse = Timer.periodic(const Duration(seconds: 20), (_) => heartbeat());
    unawaited(expiry());
    timer = Timer.periodic(const Duration(seconds: 10), (_) => expiry());
    scout ??= Timer.periodic(const Duration(seconds: 3), (_) => watch());
  }

  Future<void> listen(int epoch) async {
    try {
      final socket = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        port,
      );
      if (epoch != generation) {
        await socket.close();
        return;
      }
      server = socket;
      server!.listen(
        (frame) => adopt(Channel(frame, incoming: true), frame),
        onError: (Object error) {
          developer.log(
            'Onion service listener reported a socket error',
            name: 'Courier.start',
            level: 900,
            error: error,
          );
        },
      );
      developer.log(
        'Bound onion service listener on 127.0.0.1:$port',
        name: 'Courier.start',
        level: 800,
      );
    } catch (error) {
      developer.log(
        'Failed to bind onion service listener on 127.0.0.1:$port',
        name: 'Courier.start',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
    }
  }

  Future<void> stop({bool keep = false}) async {
    generation += 1;
    pulse?.cancel();
    pulse = null;
    timer?.cancel();
    timer = null;

    final address = self?.address;
    final held = keep ? address ?? kept : null;
    if (held != null && address != null) {
      Keeper.instance
        ..start()
        ..alerts = preferences.banners && me.availability != Availability.busy;
    }
    self = null;
    secret = null;
    focus = null;
    me = Profile();
    preferences = Preferences();

    if (held == null) {
      scout?.cancel();
      scout = null;
      renewed = null;
      await server?.close();
      server = null;
    }
    verified = null;

    for (final channel in {...channels.values, ...live}) {
      channel.close();
    }
    channels.clear();
    live.clear();
    dialing.clear();
    flushing.clear();
    noted.clear();
    transfers.clear();
    progress.clear();
    for (final pending in [...waiting.values, ...pairing.values]) {
      if (!pending.isCompleted) {
        pending.completeError(StateError('Courier stopped'));
      }
    }
    waiting.clear();
    pairing.clear();
    restored.clear();
    roster.clear();
    threads.clear();
    presence.clear();
    Mesh.instance.stop();
    Catalog.instance.stop();
    reach.value = Reach.offline;
    theme.value = ThemeMode.system;
    shielded.value = true;
    unawaited(Shield.apply(true));
    await Locker.sweep();

    final expired = {?address, ?kept}..remove(held);
    kept = held;
    for (final gone in expired) {
      await Sentinel.summon().cancel(gone);
    }
    notifyListeners();
  }

  Future<void> resume() async {
    final address = self?.address;
    if (address == null) return;
    final frames = await Keeper.instance.release(address);
    for (final frame in frames) {
      await receive(Channel.detached(), jsonEncode(frame), replay: true);
    }
    unawaited(Alerts.cancel(Alerts.held));
    if (frames.isNotEmpty) notifyListeners();
  }

  Future<void> hold(
    Channel channel,
    Map<String, dynamic> frame,
    String address,
  ) async {
    if (!authentic(frame, to: address)) return;
    final kind = frame['kind'];
    if (kind == Signal.parcel.name) {
      try {
        if ((jsonDecode(frame['body'] as String) as Map)['to'] != address) {
          return;
        }
      } catch (_) {
        return;
      }
    } else if (!{
      Signal.message.name,
      Signal.receipt.name,
      Signal.read.name,
      Signal.timer.name,
    }.contains(kind)) {
      return;
    }
    final saved = await Keeper.instance.hold(address, frame);
    if (kind != Signal.message.name || saved == false) return;
    channel.send({'v': protocol, 'kind': 'kept', 'id': frame['id']});
    if (saved == true && Keeper.instance.alerts) {
      final count = Keeper.instance.messages;
      unawaited(
        Alerts.show(
          Alerts.held,
          'Zephyron',
          count == 1 ? '1 new message' : '$count new messages',
        ),
      );
    }
  }

  Future<void> connect(int epoch) async {
    reach.value = Reach.connecting;
    try {
      await announce();
      if (epoch != generation) return;
      renewed = DateTime.now();
      unawaited(watch());
      unawaited(heartbeat());
    } catch (error) {
      if (epoch != generation) return;
      reach.value = Reach.offline;
      developer.log(
        'Tor daemon unavailable, retrying shortly',
        name: 'Courier.connect',
        level: 900,
        error: error,
      );
      Timer(const Duration(seconds: 15), () {
        if (epoch == generation) connect(epoch);
      });
    }
  }

  Future<void> announce() async {
    final identity = self;
    if (identity == null) return;
    await Sentinel.summon().publish(
      '${(await getApplicationSupportDirectory()).path}/tor',
      identity.address.replaceAll('.onion', ''),
      blob(identity.private),
    );
  }

  Future<void> watch() async {
    final address = self?.address ?? kept;
    if (address == null || renewed == null || watching) return;
    watching = true;
    final epoch = generation;
    try {
      final hosts = {
        for (final face in await NetworkInterface.list())
          for (final host in face.addresses) host.address: host.type,
      };
      final before = route;
      route = hosts.keys.toSet();
      if (before != null &&
          (before.isEmpty
              ? hosts.isNotEmpty
              : !hosts.keys.toSet().containsAll(before))) {
        moved = true;
        verified = null;
        if (self != null) {
          reach.value = hosts.isEmpty ? Reach.offline : Reach.connecting;
        }
        return;
      }
      if (hosts.isEmpty) return;
      final legacy = hosts.containsValue(InternetAddressType.IPv4);
      if (moved) {
        moved = false;
        missed = 0;
        await renew(legacy);
        return;
      }

      bool alive;
      try {
        alive = await Sentinel.summon().alive();
      } catch (_) {
        await renew(legacy);
        return;
      }
      if (epoch != generation) return;
      if (!alive) {
        lost = true;
        verified = null;
        if (self != null) reach.value = Reach.connecting;
        return;
      }
      if (lost) {
        await Sentinel.summon().restore();
        lost = false;
        verified = null;
        renewed = DateTime.now();
        return;
      }
      if (!checking) unawaited(verify(address, legacy));
    } catch (error) {
      developer.log(
        'Could not refresh the way into the Tor network',
        name: 'Courier.watch',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
    } finally {
      watching = false;
    }
  }

  Future<void> verify(String address, bool legacy) async {
    final last = verified;
    if (last != null && DateTime.now().difference(last) < interval) return;
    if (DateTime.now().difference(renewed!) < const Duration(seconds: 4)) {
      return;
    }
    checking = true;
    final epoch = generation;
    final began = renewed;
    try {
      (await Tor.connect(
        address,
        80,
        const Duration(seconds: 30),
      )).socket.destroy();
      if (epoch != generation || began != renewed || moved || lost) return;
      missed = 0;
      verified = DateTime.now();
      if (self == null || reach.value == Reach.online) return;
      reach.value = Reach.online;
      await Sentinel.summon().erase();
      for (final attempt in dialing.values.toList()) {
        if (!attempt.isCompleted) {
          attempt.completeError(StateError('Dialing afresh'));
        }
      }
      dialing.clear();
      Timer(const Duration(seconds: 1), heartbeat);
    } catch (error) {
      developer.log(
        'This address cannot be reached through Tor yet',
        name: 'Courier.verify',
        level: 900,
        error: error,
      );
      if (epoch != generation ||
          began != renewed ||
          moved ||
          lost ||
          verified != last) {
        return;
      }
      verified = null;
      final linked = live.any(
        (channel) => DateTime.now().difference(channel.heard) < horizon,
      );
      if (self != null) {
        reach.value = linked ? Reach.online : Reach.connecting;
      }
      if (DateTime.now().difference(renewed!) <
          const Duration(seconds: 25) * (1 << min(missed, 4))) {
        return;
      }
      missed += 1;
      if (error is TimeoutException && !linked) {
        await renew(legacy);
      } else {
        lost = true;
      }
    } finally {
      checking = false;
    }
  }

  Future<void> renew(bool legacy) async {
    renewed = DateTime.now();
    lost = true;
    await server?.close();
    server = null;
    await listen(generation);
    await Sentinel.summon().renew(legacy);
  }

  Future<void> heartbeat() async {
    if (Sentinel.summon().progress.value != 100 || self == null) return;
    Mesh.instance.pulse();
    Catalog.instance.pulse();
    final now = DateTime.now();
    for (final trustee in roster.values.toList()) {
      if (trustee.blocked) continue;
      final peer = trustee.address;
      if (undelivered(peer).isNotEmpty) {
        unawaited(flush(peer));
        continue;
      }
      if (!trustee.trusted) continue;
      final state = track(peer);
      final quiet =
          state.seen == null || now.difference(state.seen!) > horizon * 0.6;
      final expired =
          state.checked == null ||
          now.difference(state.checked!) > const Duration(seconds: 60);
      if (quiet && expired) unawaited(ping(peer));
    }

    try {
      await Ledger.prune('parcels', now.subtract(keep));
      for (final to in {
        for (final parcel in await Ledger.frames())
          parcel['recipient'] as String,
      }) {
        final last = forwarded[to];
        if (last != null && now.difference(last) < const Duration(minutes: 2)) {
          continue;
        }
        forwarded[to] = now;
        unawaited(
          dial(to).then((channel) => release(to, channel)).catchError((_) {}),
        );
      }
    } catch (error) {
      developer.log(
        'Could not pass on held parcels yet',
        name: 'Courier.dispatch',
        level: 800,
        error: error,
      );
    }
  }

  Presence track(String peer) => presence.putIfAbsent(peer, Presence.new);

  Presence status(String peer) => presence[peer] ?? Presence();

  bool online(String peer) {
    if (roster[peer]?.availability == Availability.invisible) return false;
    return status(peer).online;
  }

  void adopt(Channel channel, Stream<Uint8List> stream) {
    final pending = BytesBuilder(copy: false);
    live.add(channel);
    notifyListeners();
    channel.subscription = stream.listen(
      (chunk) {
        channel.received += chunk.length;
        channel.heard = DateTime.now();
        var start = 0;
        for (var index = 0; index < chunk.length; index++) {
          if (chunk[index] != 0x0A) continue;
          pending.add(chunk.sublist(start, index));
          start = index + 1;
          final text = utf8.decode(pending.takeBytes(), allowMalformed: true);
          if (text.trim().isEmpty) continue;
          channel.inbox = channel.inbox
              .then((_) => receive(channel, text))
              .catchError((Object _) {});
        }
        if (start < chunk.length) pending.add(chunk.sublist(start));
        if (pending.length > line) drop(channel);
      },
      onError: (Object _) => drop(channel),
      onDone: () => drop(channel),
      cancelOnError: true,
    );
  }

  void drop(Channel channel) {
    channel.close();
    if (live.remove(channel)) notifyListeners();
    transfers.removeWhere((_, item) => identical(item.channel, channel));
    final peer = channel.peer;
    if (peer != null && identical(channels[peer], channel)) {
      channels.remove(peer);
    }
  }

  Future<Channel> dial(String peer) {
    final open = channels[peer];
    if (open != null &&
        open.active &&
        DateTime.now().difference(open.heard) < horizon) {
      return Future.value(open);
    }
    final pending = dialing[peer];
    if (pending != null) return pending.future;
    final attempt = Completer<Channel>();
    attempt.future.ignore();
    dialing[peer] = attempt;
    final epoch = generation;
    unawaited(() async {
      try {
        final tunnel = await Tor.connect(
          peer,
          80,
          const Duration(seconds: 30) * (1 << min(track(peer).misses, 2)),
        );
        final channel = Channel(tunnel.socket, peer: peer);
        if (epoch != generation || attempt.isCompleted) {
          channel.close();
          if (attempt.isCompleted) return;
          throw StateError('Courier restarted while dialing');
        }
        adopt(channel, tunnel.stream);
        channels[peer] = channel;
        unawaited(greet(peer, channel));
        attempt.complete(channel);
      } catch (error, list) {
        if (attempt.isCompleted) return;
        attempt.completeError(error, list);
        if (epoch != generation) return;
        final now = DateTime.now();
        if ((error is TimeoutException ||
                error is StateError &&
                    (error.message.contains('introduction') ||
                        error.message.contains('descriptor not found'))) &&
            (updated == null ||
                now.difference(updated!) >=
                    (track(peer).misses == 0
                        ? const Duration(seconds: 10)
                        : const Duration(minutes: 1)))) {
          updated = now;
          unawaited(Sentinel.summon().erase());
        }
        track(peer).misses += 1;
      } finally {
        if (dialing[peer] == attempt) dialing.remove(peer);
      }
    }());
    return attempt.future;
  }

  Future<void> greet(String peer, Channel channel) async {
    if (channel.greeted || roster[peer]?.trusted != true || self == null) {
      return;
    }
    channel.greeted = true;
    Mesh.instance.greet(peer);
    Catalog.instance.greet(peer, channel);
    final known = roster[peer]!;
    channel.send(
      seal(
        Signal.hello,
        peer,
        body: jsonEncode({
          'revision': me.revision,
          'fuse': known.fuse,
          'fused': known.fused,
          'bundle': await Ratchet.bundle(self!),
        }),
      ),
    );
  }

  Future<void> pair(String peer, Channel channel) async {
    final identity = self!;
    if (await Ratchet.paired(identity, peer)) return;
    if (Ratchet.guide(identity, peer) &&
        await Ledger.read('bundle:$peer') != null) {
      return;
    }
    final waiter = pairing.putIfAbsent(peer, Completer<void>.new);
    channel.send(
      seal(
        Signal.session,
        peer,
        body: jsonEncode({
          'bundle': await Ratchet.bundle(identity),
          'want': true,
        }),
      ),
    );
    try {
      await waiter.future.timeout(const Duration(seconds: 30));
    } finally {
      if (identical(pairing[peer], waiter)) pairing.remove(peer);
    }
  }

  void settle(String peer) {
    final waiter = pairing.remove(peer);
    if (waiter != null && !waiter.isCompleted) waiter.complete();
  }

  Future<String> whisper(String peer, Channel channel, List<int> clear) async {
    await pair(peer, channel);
    try {
      return jsonEncode(await Ratchet.seal(self!, peer, clear));
    } on Unpaired {
      await Ratchet.erase(self!, peer);
      await pair(peer, channel);
      return jsonEncode(await Ratchet.seal(self!, peer, clear));
    }
  }

  Future<String?> show(
    String peer,
    Channel channel,
    String body, {
    bool repair = true,
  }) async {
    try {
      final envelope = jsonDecode(body);
      if (envelope is! Map<String, dynamic>) return null;
      return utf8.decode(await Ratchet.open(self!, peer, envelope));
    } catch (error) {
      developer.log(
        'Could not open an end-to-end encrypted frame, asking for a fresh session',
        name: 'Courier.reveal',
        level: 900,
        error: error,
      );
      if (repair) await restore(peer, channel);
      return null;
    }
  }

  Future<void> restore(String peer, Channel channel) async {
    final last = restored[peer];
    final now = DateTime.now();
    if (last != null && now.difference(last) < const Duration(seconds: 10)) {
      return;
    }
    restored[peer] = now;
    final identity = self!;
    if (Ratchet.guide(identity, peer) &&
        await Ledger.read('bundle:$peer') != null) {
      await Ratchet.erase(identity, peer);
      await open(peer, channel);
      return;
    }
    channel.send(
      seal(
        Signal.session,
        peer,
        body: jsonEncode({
          'bundle': await Ratchet.bundle(identity),
          'want': true,
        }),
      ),
    );
  }

  Future<void> open(String peer, Channel channel) async {
    final identity = self!;
    final opening = await Ratchet.seal(identity, peer, utf8.encode('{}'));
    channel.send(
      seal(
        Signal.session,
        peer,
        body: jsonEncode({
          'bundle': await Ratchet.bundle(identity),
          'init': opening,
        }),
      ),
    );
  }

  Map<String, dynamic> seal(
    Signal kind,
    String to, {
    String? id,
    String body = '',
    DateTime? time,
  }) {
    final me = self!;
    final frame = <String, dynamic>{
      'v': protocol,
      'kind': kind.name,
      'id': id ?? token(),
      'from': me.address,
      'to': to,
      'time': (time ?? DateTime.now()).millisecondsSinceEpoch,
      'body': body,
      'key': me.public,
    };
    frame['sig'] = encode(ed25519.sign(secret!, canonical(frame)));
    return frame;
  }

  Uint8List canonical(Map<String, dynamic> frame) {
    return Uint8List.fromList(
      utf8.encode(
        [
          protocol,
          frame['kind'],
          frame['id'],
          frame['from'],
          frame['to'],
          frame['time'],
          frame['body'],
        ].join('\n'),
      ),
    );
  }

  bool authentic(Map<String, dynamic> frame, {String? to}) {
    try {
      if (frame['v'] != protocol) return false;
      if (frame['to'] != (to ?? self?.address)) return false;
      if (frame['kind'] is! String || frame['id'] is! String) return false;
      if (frame['time'] is! int || frame['body'] is! String) return false;
      final key = decode(frame['key'] as String);
      if (key.length != 32) return false;
      if (Identity.onion(key) != frame['from']) return false;
      final signature = decode(frame['sig'] as String);
      return ed25519.verify(
        ed25519.PublicKey(key),
        canonical(frame),
        signature,
      );
    } catch (_) {
      return false;
    }
  }

  Future<void> receive(
    Channel channel,
    String text, {
    bool replay = false,
  }) async {
    final epoch = generation;
    final now = DateTime.now();
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map<String, dynamic>) return;

      if (self == null) {
        final address = kept;
        if (address != null) await hold(channel, decoded, address);
        return;
      }

      if (decoded['kind'] == Signal.chunk.name) {
        final id = decoded['id'];
        final transfer = id is String ? transfers[id] : null;
        if (transfer == null || !identical(transfer.channel, channel)) return;

        final sequence = decoded['seq'];
        final data = decoded['data'];
        if (sequence != transfer.next || data is! String) {
          transfers.remove(transfer.id);
          return;
        }
        try {
          transfer.buffer.add(
            await Ratchet.unwrap(transfer.key, sequence, base64.decode(data)),
          );
        } catch (_) {
          transfers.remove(transfer.id);
          return;
        }
        transfer.next += 1;
        if (transfer.buffer.length > transfer.size) {
          transfers.remove(transfer.id);
          return;
        }
        if (transfer.buffer.length < transfer.size) {
          if (transfer.next % 4 == 0) notifyListeners();
          return;
        }

        transfers.remove(transfer.id);
        final clear = transfer.buffer.takeBytes();
        if (hashing.sha256.convert(clear).toString() != transfer.checksum) {
          return;
        }

        final sealed = await Locker.write(transfer.id, clear);
        if (epoch != generation) return;
        final sent = DateTime.fromMillisecondsSinceEpoch(transfer.time);
        final message = Message(
          id: transfer.id,
          peer: transfer.peer,
          mine: false,
          kind: transfer.kind,
          text: transfer.text,
          time: sent.isAfter(now) ? now : sent,
          status: Status.delivered,
          meta: {
            ...sealed,
            if (transfer.fuse > 0) 'fuse': transfer.fuse,
            'name': transfer.name,
            'mime': transfer.mime,
            'size': transfer.size,
            'width': transfer.width,
            'height': transfer.height,
            if (transfer.duration > 0) 'duration': transfer.duration,
            'thumb': ?transfer.thumb,
          },
        );
        if (!await Ledger.record(message)) return;
        insert(message);
        if (focus == message.peer) {
          unawaited(seen(message.peer));
        } else {
          arrivals.add(message);
        }
        confirm(channel, transfer.peer, transfer.id);
        notifyListeners();
        return;
      }
      if (decoded['kind'] == 'kept') {
        final peer = channel.peer;
        final id = decoded['id'];
        if (channel.incoming || peer == null || id is! String) return;
        waiting.remove(id)?.complete();
        await update(peer, id, Status.delivered);
        return;
      }
      if (!authentic(decoded)) return;

      final from = decoded['from'] as String;
      if (roster[from]?.blocked == true) {
        drop(channel);
        return;
      }
      channel.peer ??= from;
      if (channel.peer != from) return;
      if (!replay) {
        channels[from] = channel;
        channel.used = now;
        track(from).misses = 0;
        final attempt = dialing.remove(from);
        if (attempt != null && !attempt.isCompleted) attempt.complete(channel);
        if (renewed != null && !moved) {
          if (channel.incoming && !lost) verified = now;
          reach.value = Reach.online;
        }
        unawaited(greet(from, channel));
      }

      final state = track(from);
      final previous = state.online;
      if (!replay) {
        state.seen = now;
        final offered = forwarded[from];
        if (offered == null ||
            now.difference(offered) > const Duration(seconds: 30)) {
          forwarded[from] = now;
          unawaited(release(from, channel));
        }
      }

      final id = decoded['id'] as String;
      final body = decoded['body'] as String;
      final stamp = DateTime.fromMillisecondsSinceEpoch(decoded['time'] as int);
      final signal = Signal.values.where(
        (item) => item.name == decoded['kind'],
      );
      if (signal.isEmpty) return;

      switch (signal.first) {
        case Signal.hello:
          final greeting = jsonDecode(body) as Map;
          final known = roster[from];
          if (known != null && known.revision != greeting['revision']) {
            channel.send(seal(Signal.whois, from));
          }
          final fused = greeting['fused'];
          if (known != null &&
              known.trusted &&
              fused is int &&
              fused > known.fused) {
            known
              ..fuse = clamp(greeting['fuse'])
              ..fused = fused;
            await Ledger.keep(known);
          }
          await Ratchet.update(from, greeting['bundle']);
          if (Ratchet.guide(self!, from)) settle(from);
        case Signal.whois:
          if (roster[from]?.trusted == true) {
            channel.send(
              seal(
                Signal.profile,
                from,
                body: jsonEncode(me.toJson(banner: false)),
              ),
            );
            channel.send(seal(Signal.banner, from, body: cover()));
          }
        case Signal.profile:
          final known = roster[from];
          if (known == null || known.blocked) break;
          final profile = Profile.fromJson(
            Map<String, dynamic>.from(jsonDecode(body) as Map),
          );
          final mailbox = Identity.restore(profile.mailbox);
          known.mailbox = Identity.valid(mailbox) ? mailbox : '';
          known
            ..alias = profile.name
            ..biography = profile.biography
            ..mood = profile.mood
            ..availability = profile.availability
            ..avatar = (profile.avatar?.length ?? 0) <= portrait
                ? profile.avatar
                : null
            ..revision = profile.revision;
          await Ledger.keep(known);
        case Signal.message:
          await incoming(
            from,
            id,
            stamp,
            body,
            channel: channel,
            reply: () => confirm(channel, from, id),
          );
        case Signal.file:
          if (await Ledger.exists(id)) {
            confirm(channel, from, id);
            break;
          }
          final inner = await show(from, channel, body);
          if (inner == null) break;
          final data = Map<String, dynamic>.from(jsonDecode(inner) as Map);
          final secret = data['key'];
          if (secret is! String) break;
          final key = base64.decode(secret);
          if (key.length != 32) break;
          final kind = Kind.values.firstWhere(
            (item) => item.name == data['kind'],
            orElse: () => Kind.text,
          );
          if (!const {
            Kind.image,
            Kind.gif,
            Kind.file,
            Kind.voice,
            Kind.video,
          }.contains(kind)) {
            break;
          }
          final size = data['size'];
          final checksum = '${data['sha'] ?? ''}';
          if (size is! int || size <= 0 || size > Locker.limit) break;
          if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(checksum)) break;
          if (!await accept(from)) break;

          final active = transfers.values
              .where((item) => item.peer == from)
              .length;
          if (active >= 3 || transfers.containsKey(id)) break;

          final name = Profile.clip(
            data['name'],
            120,
          ).replaceAll(RegExp(r'[/\\]'), '_');
          transfers[id] = Transfer(
            id: id,
            peer: from,
            channel: channel,
            kind: kind,
            text: Profile.clip(data['text'], limit),
            name: name.isEmpty ? 'file' : name,
            mime: Profile.clip(data['mime'], 80),
            checksum: checksum,
            size: size,
            width: switch (data['width']) {
              final int value when value > 0 && value < 20000 => value,
              _ => 0,
            },
            height: switch (data['height']) {
              final int value when value > 0 && value < 20000 => value,
              _ => 0,
            },
            time: stamp.millisecondsSinceEpoch,
            fuse: clamp(data['fuse']),
            key: key,
            duration: switch (data['duration']) {
              final int value when value > 0 && value < 24 * 3600 * 1000 =>
                value,
              _ => 0,
            },
            thumb: switch (data['thumb']) {
              final String value
                  when kind == Kind.video &&
                      value.length <= Still.limit * 4 ~/ 3 + 4 =>
                value,
              _ => null,
            },
          );
        case Signal.chunk:
          break;
        case Signal.receipt:
          waiting.remove(id)?.complete();
          await update(from, id, Status.delivered);
        case Signal.read:
          for (final item in body.split(',')) {
            await update(from, item, Status.read);
          }
        case Signal.typing:
          state.typing = now.add(const Duration(seconds: 6));
          Timer(const Duration(seconds: 6, milliseconds: 50), notifyListeners);
        case Signal.ping:
          if (roster[from]?.trusted == true && !invisible) {
            channel.send(seal(Signal.pong, from, id: id));
          }
        case Signal.pong:
          waiting.remove(id)?.complete();
        case Signal.mesh:
          await Mesh.instance.receive(from, channel, body);
        case Signal.listing:
          await Catalog.instance.receive(from, channel, body);
        case Signal.call:
          await Stage.instance.call(from, channel, body);
        case Signal.parcel:
          final data = jsonDecode(body) as Map;
          final to = data['to'];
          final inner = data['frame'];
          if (to is! String || inner is! Map<String, dynamic>) break;
          if (to == self!.address) {
            await unwrap(from, channel, inner);
          } else if (inner['to'] == to && Identity.valid(to)) {
            await carry(from, channel, to, inner);
          }
        case Signal.held:
          for (final entry in threads.entries) {
            if (entry.value.any((item) => item.id == id && item.mine)) {
              await update(entry.key, id, Status.sent);
            }
          }
        case Signal.timer:
          final chosen = jsonDecode(body) as Map;
          final known = roster[from];
          final fused = chosen['fused'];
          if (known != null &&
              known.trusted &&
              fused is int &&
              fused > known.fused) {
            known
              ..fuse = clamp(chosen['fuse'])
              ..fused = fused;
            await Ledger.keep(known);
          }
        case Signal.session:
          final exchange = jsonDecode(body) as Map;
          await Ratchet.update(from, exchange['bundle']);
          final opening = exchange['init'];
          if (opening is Map<String, dynamic>) {
            if (!Ratchet.guide(self!, from)) {
              try {
                await Ratchet.open(self!, from, opening);
              } catch (_) {}
            }
            settle(from);
          } else if (Ratchet.guide(self!, from)) {
            if (exchange['want'] == true ||
                !await Ratchet.paired(self!, from)) {
              await Ratchet.erase(self!, from);
              await open(from, channel);
            }
            settle(from);
          } else if (exchange['want'] == true) {
            channel.send(
              seal(
                Signal.session,
                from,
                body: jsonEncode({'bundle': await Ratchet.bundle(self!)}),
              ),
            );
          }
        case Signal.banner:
          final known = roster[from];
          if (known == null || known.blocked) break;
          final image = (jsonDecode(body) as Map)['banner'];
          if (image is! String) break;
          final bytes = image.isEmpty ? null : base64.decode(image);
          if ((bytes?.length ?? 0) > banner) break;
          known.banner = bytes;
          await Ledger.keep(known);
      }

      if (epoch != generation) return;
      if (!previous && undelivered(from).isNotEmpty) unawaited(flush(from));
      notifyListeners();
    } catch (error) {
      developer.log(
        'Failed to process an inbound frame',
        name: 'Courier.receive',
        level: 900,
        error: error,
      );
    }
  }

  static int clamp(Object? value) =>
      value is int && value > 0 ? min(value, Fuse.limit) : 0;

  Future<void> fuse(String peer, int seconds) async {
    final known = roster[peer];
    if (known == null) return;
    known
      ..fuse = clamp(seconds)
      ..fused = DateTime.now().millisecondsSinceEpoch;
    await Ledger.keep(known);
    notifyListeners();
    try {
      (await dial(peer)).send(
        seal(
          Signal.timer,
          peer,
          body: jsonEncode({'fuse': known.fuse, 'fused': known.fused}),
        ),
      );
    } catch (_) {}
  }

  Future<void> expiry() async {
    final now = DateTime.now();
    for (final message in [
      for (final list in threads.values)
        for (final message in list)
          if (message.expiry?.isBefore(now) ?? false) message,
    ]) {
      try {
        await erase(message);
      } catch (error) {
        developer.log(
          'Failed to delete an expired message',
          name: 'Courier.expire',
          level: 900,
          error: error,
        );
      }
    }
  }

  Map<String, dynamic> timed(String peer) {
    final seconds = roster[peer]?.fuse ?? 0;
    return seconds > 0 ? {'fuse': seconds} : {};
  }

  Future<void> incoming(
    String from,
    String id,
    DateTime stamp,
    String body, {
    required Channel channel,
    required void Function() reply,
    bool through = false,
  }) async {
    final epoch = generation;
    final now = DateTime.now();
    if (await Ledger.exists(id)) {
      reply();
      return;
    }
    final inner = await show(from, channel, body, repair: !through);
    if (inner == null) return;
    var kind = Kind.text;
    var words = inner;
    var meta = <String, dynamic>{};
    var fuse = 0;
    try {
      final envelope = jsonDecode(inner);
      if (envelope is Map<String, dynamic>) {
        kind = Kind.values.firstWhere(
          (item) => item.name == envelope['kind'],
          orElse: () => Kind.text,
        );
        words = envelope['text'] as String? ?? '';
        final remaining = envelope['meta'];
        if (remaining is Map<String, dynamic>) meta = remaining;
        fuse = clamp(envelope['fuse']);
      }
    } catch (_) {}

    if (kind == Kind.invite) {
      final invitation = Mesh.valid(meta, from);
      if (invitation == null) return;
      meta = invitation;
      words = '';
    } else if (kind == Kind.card) {
      final address = Identity.restore(
        '${meta['address'] ?? ''}'.toLowerCase(),
      );
      if (!Identity.valid(address)) return;
      meta = {'address': address, 'name': Profile.clip(meta['name'], 64)};
      words = '';
    } else if (kind != Kind.text || words.trim().isEmpty) {
      return;
    } else {
      meta = {};
    }
    if (words.length > limit || !await accept(from)) return;
    if (fuse > 0) meta['fuse'] = fuse;

    if (!await Ledger.exists(id)) {
      final message = Message(
        id: id,
        peer: from,
        mine: false,
        kind: kind,
        text: words,
        meta: meta,
        time: stamp.isAfter(now) ? now : stamp,
        status: Status.delivered,
      );
      if (!await Ledger.record(message) || epoch != generation) return;
      insert(message);
      if (focus == message.peer) {
        unawaited(seen(message.peer));
      } else {
        arrivals.add(message);
      }
    }
    reply();
  }

  Future<void> unwrap(
    String relay,
    Channel channel,
    Map<String, dynamic> frame,
  ) async {
    if (!authentic(frame)) return;
    final sender = frame['from'] as String;
    if (sender == relay || roster[sender]?.blocked == true) return;
    final id = frame['id'] as String;
    switch (frame['kind']) {
      case 'message':
        await incoming(
          sender,
          id,
          DateTime.fromMillisecondsSinceEpoch(frame['time'] as int),
          frame['body'] as String,
          channel: channel,
          through: true,
          reply: () {
            final receipt = seal(Signal.receipt, sender, id: id);
            final direct = channels[sender];
            if (direct != null && direct.active) {
              direct.send(receipt);
            } else {
              channel.send(
                seal(
                  Signal.parcel,
                  relay,
                  body: jsonEncode({'to': sender, 'frame': receipt}),
                ),
              );
            }
          },
        );
      case 'receipt':
        waiting.remove(id)?.complete();
        entrusted.remove(id);
        await update(sender, id, Status.delivered);
    }
    notifyListeners();
  }

  Future<void> carry(
    String from,
    Channel channel,
    String to,
    Map<String, dynamic> frame,
  ) async {
    if (!((preferences.carry &&
                ((roster[from]?.trusted == true) ||
                    roster[to]?.trusted == true)) ||
            (preferences.serve.isNotEmpty && preferences.serve == to)) ||
        roster[from]?.blocked == true) {
      return;
    }
    final id = frame['id'];
    if (id is! String) return;
    if (!(await Ledger.hold(
      id: id,
      sender: from,
      recipient: to,
      frame: jsonEncode(frame),
    ))) {
      return;
    }
    channel.send(seal(Signal.held, from, id: id));
    final open = channels[to];
    if (open != null && open.active) unawaited(release(to, open));
  }

  Future<void> release(String to, Channel channel) async {
    for (final parcel in await Ledger.frames(recipient: to)) {
      if (await channel.send(
        seal(
          Signal.parcel,
          to,
          body: jsonEncode({
            'to': to,
            'frame':
                jsonDecode(parcel['frame'] as String) as Map<String, dynamic>,
          }),
        ),
      )) {
        await Ledger.release(parcel['id'] as String);
      }
    }
  }

  Map<String, dynamic> envelope(Message message) => {
    'kind': message.kind.name,
    'text': message.text,
    'meta': switch (message.kind) {
      Kind.card => {
        'address': message.meta['address'],
        'name': message.meta['name'],
      },
      Kind.invite => {
        for (final key in [
          'community',
          'name',
          'about',
          'key',
          'keys',
          'founder',
          'created',
          'group',
        ])
          key: message.meta[key],
      },
      _ => const <String, dynamic>{},
    },
    'fuse': message.fuse,
  };

  void confirm(Channel channel, String peer, String id) {
    unawaited(
      wait().then((_) {
        if (self == null) return;
        channel.send(seal(Signal.receipt, peer, id: id));
      }),
    );
  }

  Future<bool> accept(String from) async {
    final known = roster[from];
    if (known != null) return !known.blocked;
    if (!preferences.strangers) return false;
    final stranger = Trustee(address: from, trust: Trust.stranger);
    roster[from] = stranger;
    await Ledger.keep(stranger);
    return true;
  }

  void insert(Message message) {
    final list = threads.putIfAbsent(message.peer, () => []);
    var index = list.length;
    while (index > 0 && list[index - 1].time.isAfter(message.time)) {
      index -= 1;
    }
    list.insert(index, message);
  }

  Future<void> update(String peer, String id, Status status) async {
    final list = threads[peer];
    if (list == null) return;
    for (final message in list.reversed) {
      if (message.id != id) continue;
      if (!message.mine || message.status.index >= status.index) return;
      message.status = status;
      await Ledger.mark(id, status);
      notifyListeners();
      return;
    }
  }

  Future<void> send(String peer, String text) async {
    final body = text.trim();
    if (body.isEmpty || self == null) return;
    await grant(peer);

    for (var index = 0; index < body.length; index += limit) {
      await queue(
        Message(
          id: token(),
          peer: peer,
          mine: true,
          text: body.substring(index, min(index + limit, body.length)),
          time: DateTime.now(),
          meta: timed(peer),
        ),
      );
    }
    noted.remove(peer);
    unawaited(flush(peer));
  }

  Future<void> attach(
    String peer,
    Uint8List bytes, {
    required Kind kind,
    required String name,
    String? mime,
    int width = 0,
    int height = 0,
    int duration = 0,
    Uint8List? thumb,
    String caption = '',
  }) async {
    if (self == null) return;
    if (bytes.length > Locker.limit) {
      throw const FormatException('Attachments are limited to 25 MB.');
    }
    await grant(peer);
    final id = token();
    final sealed = await Locker.write(id, bytes);
    await queue(
      Message(
        id: id,
        peer: peer,
        mine: true,
        kind: kind,
        text: caption.trim(),
        time: DateTime.now(),
        meta: {
          ...sealed,
          ...timed(peer),
          'name': name,
          'mime': mime ?? Locker.mime(name),
          'size': bytes.length,
          'width': width,
          'height': height,
          if (duration > 0) 'duration': duration,
          if (thumb != null && thumb.length <= Still.limit)
            'thumb': base64.encode(thumb),
        },
      ),
    );
    unawaited(flush(peer));
  }

  Future<void> share(String peer, Trustee card) async {
    if (self == null) return;
    await grant(peer);
    await queue(
      Message(
        id: token(),
        peer: peer,
        mine: true,
        kind: Kind.card,
        text: '',
        time: DateTime.now(),
        meta: {'address': card.address, 'name': card.label, ...timed(peer)},
      ),
    );
    unawaited(flush(peer));
  }

  Future<void> queue(Message message) async {
    insert(message);
    notifyListeners();
    await Ledger.record(message);
  }

  Future<void> grant(String peer) async {
    final known = roster[peer];
    if (known != null && known.stranger) await trust(peer, Trust.trustee);
  }

  List<Message> undelivered(String peer) {
    return (threads[peer] ?? const <Message>[])
        .where(
          (item) => item.mine && item.status.index < Status.delivered.index,
        )
        .toList();
  }

  Future<void> flush(String peer) async {
    if (!flushing.add(peer)) return;
    final epoch = generation;
    try {
      for (final message in undelivered(peer)) {
        if (epoch != generation) return;
        await wait();
        if (epoch != generation) return;
        final Channel channel;
        try {
          channel = await dial(peer);
        } catch (_) {
          entrusting:
          {
            final identity = self;
            if (identity == null) break entrusting;
            final pending = undelivered(peer)
                .where(
                  (item) =>
                      !item.attachment &&
                      item.status == Status.sending &&
                      !entrusted.contains(item.id),
                )
                .toList();
            if (pending.isEmpty) break entrusting;
            final mailbox = roster[peer]?.mailbox ?? '';
            final carriers = <String>[
              if (mailbox.isNotEmpty &&
                  mailbox != identity.address &&
                  roster[mailbox]?.blocked != true)
                mailbox,
              for (final trustee in roster.values)
                if (trustee.trusted &&
                    trustee.address != peer &&
                    trustee.address != mailbox &&
                    online(trustee.address))
                  trustee.address,
            ].take(2).toList();
            if (carriers.isEmpty) break entrusting;
            for (final item in pending) {
              final Map<String, dynamic> sealed;
              try {
                sealed = await Ratchet.seal(
                  identity,
                  peer,
                  utf8.encode(jsonEncode(envelope(item))),
                );
              } on Unpaired {
                break entrusting;
              }
              final frame = seal(
                Signal.message,
                peer,
                id: item.id,
                body: jsonEncode(sealed),
                time: item.time,
              );
              for (final relay in carriers) {
                try {
                  (await dial(relay)).send(
                    seal(
                      Signal.parcel,
                      relay,
                      body: jsonEncode({'to': peer, 'frame': frame}),
                    ),
                  );
                } catch (_) {}
              }
              entrusted.add(item.id);
            }
          }
          rethrow;
        }
        final confirmation = Completer<void>();
        waiting[message.id] = confirmation;

        if (message.attachment) {
          final clear = await Locker.load(message);
          final key = Ratchet.random(32);
          final manifest = await whisper(
            peer,
            channel,
            utf8.encode(
              jsonEncode({
                'kind': message.kind.name,
                'text': message.text,
                'name': message.name,
                'mime': message.mime,
                'size': clear.length,
                'width': message.width,
                'height': message.height,
                'duration': message.duration.inMilliseconds,
                'thumb': ?message.meta['thumb'],
                'sha': hashing.sha256.convert(clear).toString(),
                'fuse': message.fuse,
                'key': base64.encode(key),
              }),
            ),
          );
          if (!(await channel.send(
            seal(
              Signal.file,
              peer,
              id: message.id,
              time: message.time,
              body: manifest,
            ),
          ))) {
            throw const SocketException('Channel closed');
          }

          var sequence = 0;
          for (var offset = 0; offset < clear.length; offset += slice) {
            final end = min(offset + slice, clear.length);
            final written = await channel.send({
              'v': protocol,
              'kind': Signal.chunk.name,
              'id': message.id,
              'seq': sequence,
              'data': base64.encode(
                await Ratchet.wrap(
                  key,
                  sequence,
                  clear.sublist(offset, end),
                  width: slice,
                ),
              ),
            });
            if (!written) {
              throw const SocketException('Channel closed mid transfer');
            }
            sequence += 1;
            progress[message.id] = end / clear.length;
            if (sequence % 4 == 0 || end == clear.length) notifyListeners();
          }
        } else {
          if (!(await channel.send(
            seal(
              Signal.message,
              peer,
              id: message.id,
              body: await whisper(
                peer,
                channel,
                utf8.encode(jsonEncode(envelope(message))),
              ),
              time: message.time,
            ),
          ))) {
            throw const SocketException('Channel closed');
          }
        }
        await update(peer, message.id, Status.sent);

        final timeout = Duration(
          seconds: 30 + (message.attachment ? message.size ~/ 16384 : 0),
        );
        try {
          await Future.any([
            confirmation.future,
            channel.gone.future,
          ]).timeout(timeout);
          if (!confirmation.isCompleted) {
            throw const SocketException('Channel closed before the receipt');
          }
        } catch (_) {
          drop(channel);
          if (message.status == Status.sent) {
            message.status = Status.sending;
            notifyListeners();
          }
          rethrow;
        }
        progress.remove(message.id);
        await update(peer, message.id, Status.delivered);
      }
    } catch (error) {
      developer.log(
        'Delivery to peer paused, will retry on the next heartbeat',
        name: 'Courier.flush',
        level: 800,
        error: error,
      );
    } finally {
      flushing.remove(peer);
    }
  }

  Future<int?> ping(
    String peer, {
    Duration limit = const Duration(seconds: 30),
  }) async {
    final state = track(peer);
    state.checked = DateTime.now();
    final clock = Stopwatch()..start();
    final id = token();
    Channel? channel;
    try {
      channel = await dial(peer);
      final confirmation = Completer<void>();
      waiting[id] = confirmation;
      channel.send(seal(Signal.ping, peer, id: id));
      await confirmation.future.timeout(limit);
      state.latency = clock.elapsedMilliseconds;
      state.seen = DateTime.now();
      notifyListeners();
      return state.latency;
    } catch (_) {
      waiting.remove(id);
      if (channel != null && !flushing.contains(peer)) {
        drop(channel);
        verified = null;
      }
      state.latency = null;
      notifyListeners();
      return null;
    }
  }

  void typing(String peer) {
    if (!preferences.typing || invisible || roster[peer]?.trusted != true) {
      return;
    }
    final channel = channels[peer];
    if (channel == null || !channel.active || self == null) return;
    final last = noted[peer];
    if (last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 3)) {
      return;
    }
    noted[peer] = DateTime.now();
    channel.send(seal(Signal.typing, peer));
  }

  Future<void> seen(String peer) async {
    unawaited(Alerts.cancel(Alerts.slot(peer)));
    final fresh = (threads[peer] ?? const <Message>[])
        .where((item) => !item.mine && item.status != Status.read)
        .toList();
    if (fresh.isEmpty) return;
    for (final message in fresh) {
      message.status = Status.read;
    }
    notifyListeners();
    try {
      for (final message in fresh) {
        await Ledger.mark(message.id, Status.read);
      }
    } catch (error) {
      developer.log(
        'Failed to persist read state for conversation',
        name: 'Courier.seen',
        level: 900,
        error: error,
      );
      return;
    }
    if (!preferences.receipts || invisible || roster[peer]?.trusted != true) {
      return;
    }
    try {
      await wait();
      if (self == null) return;
      (await dial(peer)).send(
        seal(Signal.read, peer, body: fresh.map((item) => item.id).join(',')),
      );
    } catch (_) {}
  }

  String cover() => jsonEncode({
    'banner': me.banner == null || me.banner!.length > banner
        ? ''
        : base64.encode(me.banner!),
  });

  Future<void> publish(Profile profile) async {
    profile.revision = DateTime.now().millisecondsSinceEpoch;
    me = profile;
    await Ledger.write('profile', profile.toJson());
    notifyListeners();
    final body = jsonEncode(profile.toJson(banner: false));
    final image = cover();
    for (final entry in channels.entries.toList()) {
      if (!entry.value.active || roster[entry.key]?.trusted != true) continue;
      entry.value.send(seal(Signal.profile, entry.key, body: body));
      entry.value.send(seal(Signal.banner, entry.key, body: image));
    }
  }

  Future<void> configure(Preferences incoming) async {
    final active = preferences.listed != incoming.listed;
    preferences = incoming;
    theme.value = incoming.theme;
    if (shielded.value != incoming.shield) {
      shielded.value = incoming.shield;
      unawaited(Shield.apply(incoming.shield));
    }
    await Ledger.write('preferences', incoming.toJson());
    notifyListeners();
    if (active) unawaited(Catalog.instance.update());
  }

  Future<Trustee> add(String address, String nickname) async {
    final target = Identity.restore(address.trim().toLowerCase());
    if (!Identity.valid(target)) {
      throw const FormatException('That is not a valid v3 onion address.');
    }
    if (target == self?.address) {
      throw const FormatException('That is your own discovery key.');
    }
    final trustee = roster[target] ?? Trustee(address: target);
    if (nickname.trim().isNotEmpty) trustee.nickname = nickname.trim();
    trustee
      ..trust = Trust.trustee
      ..archived = false;
    roster[target] = trustee;
    await Ledger.keep(trustee);
    notifyListeners();
    unawaited(ping(target));
    return trustee;
  }

  Future<void> trust(String peer, Trust level) async {
    final trustee = roster[peer];
    if (trustee == null) return;
    trustee.trust = level;
    await Ledger.keep(trustee);
    if (level == Trust.blocked) {
      final channel = channels.remove(peer);
      if (channel != null) drop(channel);
      presence.remove(peer);
    } else if (level == Trust.trustee) {
      final channel = channels[peer];
      if (channel != null && channel.active) unawaited(greet(peer, channel));
    }
    notifyListeners();
  }

  Future<void> amend(Trustee trustee) async {
    roster[trustee.address] = trustee;
    await Ledger.keep(trustee);
    notifyListeners();
  }

  Future<void> remove(String address) async {
    final history = threads.remove(address) ?? const <Message>[];
    roster.remove(address);
    presence.remove(address);
    final channel = channels.remove(address);
    if (channel != null) drop(channel);
    await Ledger.forget(address);
    for (final message in history.where((item) => item.attachment)) {
      await Locker.drop(message);
    }
    notifyListeners();
  }

  Future<void> clear(String address) async {
    final history = threads.remove(address) ?? const <Message>[];
    await Ledger.clear(address);
    for (final message in history.where((item) => item.attachment)) {
      await Locker.drop(message);
    }
    notifyListeners();
  }

  Future<void> erase(Message message) async {
    threads[message.peer]?.removeWhere((item) => item.id == message.id);
    await Ledger.erase(message.id);
    if (message.attachment) await Locker.drop(message);
    notifyListeners();
  }

  Message? last(String peer) {
    final list = threads[peer];
    return list == null || list.isEmpty ? null : list.last;
  }

  int unread(String peer) {
    return (threads[peer] ?? const <Message>[])
        .where((item) => !item.mine && item.status != Status.read)
        .length;
  }

  static String link(String address, String name) {
    return Uri(
      scheme: 'zephyron',
      host: 'trustee',
      path: '/$address',
      queryParameters: name.trim().isEmpty ? null : {'name': name.trim()},
    ).toString();
  }

  static ({String address, String name})? parse(String text) {
    final match = RegExp(r'[a-z2-7]{56}\.onion').firstMatch(text.toLowerCase());
    if (match == null) return null;
    var name = '';
    try {
      name = Uri.parse(text.trim()).queryParameters['name'] ?? '';
    } catch (_) {}
    return (address: Identity.restore(match.group(0)!), name: name);
  }

  static List<String> safety(String alpha, String beta) {
    final keys = [Identity.key(alpha), Identity.key(beta)]
      ..sort((left, right) {
        for (var index = 0; index < left.length; index++) {
          final gap = left[index] - right[index];
          if (gap != 0) return gap;
        }
        return 0;
      });
    final digest = hashing.sha512.convert([
      ...utf8.encode('zephyron safety'),
      ...keys[0],
      ...keys[1],
    ]).bytes;
    return List.generate(6, (group) {
      var value = 0;
      for (var index = 0; index < 5; index++) {
        value = (value * 256 + digest[group * 5 + index]) % 100000;
      }
      return value.toString().padLeft(5, '0');
    });
  }

  static String token() {
    final random = Random.secure();
    return encode(List<int>.generate(16, (_) => random.nextInt(256)));
  }

  static String encode(List<int> bytes) {
    return bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }

  static Uint8List decode(String text) {
    if (text.length.isOdd) throw const FormatException('Odd length hex');
    final bytes = Uint8List(text.length ~/ 2);
    for (var index = 0; index < bytes.length; index++) {
      bytes[index] = int.parse(
        text.substring(index * 2, index * 2 + 2),
        radix: 16,
      );
    }
    return bytes;
  }
}
