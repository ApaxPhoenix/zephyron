import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as hashing;
import 'package:cryptography/cryptography.dart';
import 'package:zephyron/models/person/identity.dart';
import 'package:zephyron/services/store/ledger.dart';
import 'package:zephyron/services/native/capsule.dart';

class Unreadable implements Exception {
  final String reason;

  const Unreadable(this.reason);

  @override
  String toString() => 'Unreadable message: $reason';
}

class Unpaired implements Exception {
  const Unpaired();
}

class Pair {
  final Uint8List secret;
  final Uint8List public;

  const Pair(this.secret, this.public);

  static final X25519 curve = X25519();

  static Future<Pair> fresh() async {
    final pair = await curve.newKeyPairFromSeed(Ratchet.random(32));
    final public = await pair.extractPublicKey();
    return Pair(
      Uint8List.fromList(await pair.extractPrivateKeyBytes()),
      Uint8List.fromList(public.bytes),
    );
  }

  Future<Uint8List> accept(List<int> remote) async {
    final shared = await curve.sharedSecretKey(
      keyPair: SimpleKeyPairData(
        secret,
        publicKey: SimplePublicKey(public, type: KeyPairType.x25519),
        type: KeyPairType.x25519,
      ),
      remotePublicKey: SimplePublicKey(remote, type: KeyPairType.x25519),
    );
    return Uint8List.fromList(await shared.extractBytes());
  }

  Map<String, dynamic> toJson() => {
    'secret': base64.encode(secret),
    'public': base64.encode(public),
  };

  factory Pair.fromJson(Map<String, dynamic> fields) => Pair(
    base64.decode(fields['secret'] as String),
    base64.decode(fields['public'] as String),
  );
}

class Bond {
  Uint8List root;
  Pair mine;
  Uint8List? theirs;
  Uint8List? sending;
  Uint8List? receiving;
  int sent;
  int received;
  int previous;

  final Map<String, String> skipped;

  Map<String, dynamic>? opening;

  bool quantum;

  Bond({
    required this.root,
    required this.mine,
    this.theirs,
    this.sending,
    this.receiving,
    this.sent = 0,
    this.received = 0,
    this.previous = 0,
    Map<String, String>? skipped,
    this.opening,
    this.quantum = false,
  }) : skipped = skipped ?? {};

  Map<String, dynamic> toJson() => {
    'root': base64.encode(root),
    'mine': mine.toJson(),
    'theirs': theirs == null ? null : base64.encode(theirs!),
    'sending': sending == null ? null : base64.encode(sending!),
    'receiving': receiving == null ? null : base64.encode(receiving!),
    'sent': sent,
    'received': received,
    'previous': previous,
    'skipped': skipped,
    'opening': opening,
    'quantum': quantum,
  };

  factory Bond.fromJson(Map<String, dynamic> fields) {
    Uint8List? bytes(Object? value) =>
        value is String ? base64.decode(value) : null;
    return Bond(
      root: base64.decode(fields['root'] as String),
      mine: Pair.fromJson(Map<String, dynamic>.from(fields['mine'] as Map)),
      theirs: bytes(fields['theirs']),
      sending: bytes(fields['sending']),
      receiving: bytes(fields['receiving']),
      sent: fields['sent'] as int? ?? 0,
      received: fields['received'] as int? ?? 0,
      previous: fields['previous'] as int? ?? 0,
      skipped: Map<String, String>.from(fields['skipped'] as Map? ?? {}),
      opening: fields['opening'] == null
          ? null
          : Map<String, dynamic>.from(fields['opening'] as Map),
      quantum: fields['quantum'] as bool? ?? false,
    );
  }
}

class Ratchet {
  static const Duration rotation = Duration(days: 7);

  static const Duration retention = Duration(days: 30);

  static const int gap = 500;
  static const int cache = 1000;

  static final Map<String, Future<void>> locks = {};

  static const int floor = 256;

  static int bucket(int length) {
    var size = floor;
    while (size < length) {
      size *= 2;
    }
    return size;
  }

  static Uint8List pad(List<int> clear, {int? width}) {
    final size = width ?? bucket(clear.length + 4);
    if (clear.length + 4 > size) {
      throw ArgumentError('${clear.length} bytes do not fit in $size');
    }
    final output = Uint8List(size);
    ByteData.view(output.buffer).setUint32(0, clear.length);
    output.setRange(4, 4 + clear.length, clear);
    return output;
  }

  static Uint8List trim(Uint8List padded) {
    if (padded.length < 4) throw const Unreadable('too short to unpad');
    final length = ByteData.view(
      padded.buffer,
      padded.offsetInBytes,
    ).getUint32(0);
    if (length > padded.length - 4) throw const Unreadable('bad padding');
    return Uint8List.sublistView(padded, 4, 4 + length);
  }

  static Uint8List random(int length) {
    final source = Random.secure();
    return Uint8List.fromList(
      List<int>.generate(length, (_) => source.nextInt(256)),
    );
  }

  static Future<Pair> identity(Identity self) async {
    final seed = Uint8List.fromList([
      for (var index = 0; index < 32; index++)
        int.parse(self.private.substring(index * 2, index * 2 + 2), radix: 16),
    ]);
    final pair = await Pair.curve.newKeyPairFromSeed(
      hashing.sha256.convert([...utf8.encode('zephyron/ik'), ...seed]).bytes,
    );
    final public = await pair.extractPublicKey();
    return Pair(
      Uint8List.fromList(await pair.extractPrivateKeyBytes()),
      Uint8List.fromList(public.bytes),
    );
  }

  static bool guide(Identity self, String peer) =>
      self.address.compareTo(peer) < 0;

  static Future<List<Map<String, dynamic>>> prekeys(Identity self) async {
    final list =
        ((await Ledger.read('prekeys:${self.address}'))?['keys']
                    as List<dynamic>? ??
                const [])
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
    final now = DateTime.now().millisecondsSinceEpoch;
    if (list.isNotEmpty &&
        now - (list.last['created'] as int) < rotation.inMilliseconds) {
      if (Capsule.available && list.last['kem'] == null) {
        list.last['kem'] = capsule();
        await Ledger.write('prekeys:${self.address}', {'keys': list});
      }
      return list;
    }

    list.add({
      'id': list.isEmpty ? 1 : (list.last['id'] as int) + 1,
      'created': now,
      ...(await Pair.fresh()).toJson(),
      if (Capsule.available) 'kem': capsule(),
    });
    list.removeWhere(
      (item) =>
          item != list.last &&
          now - (item['created'] as int) > retention.inMilliseconds,
    );
    await Ledger.write('prekeys:${self.address}', {'keys': list});
    return list;
  }

  static Map<String, String> capsule() {
    final pair = Capsule.pair();
    return {
      'public': base64.encode(pair.public),
      'secret': base64.encode(pair.secret),
    };
  }

  static Future<Map<String, dynamic>> bundle(Identity self) async {
    final current = (await prekeys(self)).last;
    final capsule = current['kem'] as Map?;
    return {
      'ik': base64.encode((await identity(self)).public),
      'id': current['id'],
      'spk': current['public'],
      if (capsule != null) 'pq': capsule['public'],
    };
  }

  static Future<void> update(String peer, Object? bundle) async {
    if (bundle is! Map) return;
    final anchor = bundle['ik'];
    final signed = bundle['spk'];
    final id = bundle['id'];
    if (anchor is! String || signed is! String || id is! int) return;
    if (base64.decode(anchor).length != 32 ||
        base64.decode(signed).length != 32) {
      return;
    }
    final lattice = bundle['pq'];
    await Ledger.write('bundle:$peer', {
      'ik': anchor,
      'spk': signed,
      'id': id,
      if ((lattice is String &&
          base64.decode(lattice).length == Capsule.publics))
        'pq': lattice,
    });
  }

  static String slot(Identity self, String peer) =>
      'ratchet:${self.address}:$peer';

  static Future<Bond?> session(Identity self, String peer) async {
    final saved = await Ledger.read(slot(self, peer));
    return saved == null ? null : Bond.fromJson(saved);
  }

  static Future<void> keep(Identity self, String peer, Bond state) =>
      Ledger.write(slot(self, peer), state.toJson());

  static Future<bool> paired(Identity self, String peer) async =>
      await Ledger.read(slot(self, peer)) != null;

  static Future<void> erase(Identity self, String peer) =>
      Ledger.drop(slot(self, peer));

  static Future<Uint8List> derive(
    List<int> material, {
    List<int> salt = const [],
    required String data,
    int length = 32,
  }) async {
    return Uint8List.fromList(
      await (await Hkdf(hmac: Hmac.sha256(), outputLength: length).deriveKey(
        secretKey: SecretKey(material),
        nonce: salt,
        info: utf8.encode(data),
      )).extractBytes(),
    );
  }

  static Future<(Uint8List, Uint8List)> step(
    Uint8List root,
    Uint8List shared,
  ) async {
    final output = await derive(
      shared,
      salt: root,
      data: 'zephyron/ratchet',
      length: 64,
    );
    return (output.sublist(0, 32), output.sublist(32));
  }

  static (Uint8List, Uint8List) move(Uint8List chain) {
    final mac = hashing.Hmac(hashing.sha256, chain);
    return (
      Uint8List.fromList(mac.convert([2]).bytes),
      Uint8List.fromList(mac.convert([1]).bytes),
    );
  }

  static Future<Bond> start(Identity self, String peer) async {
    final saved = await Ledger.read('bundle:$peer');
    if (saved == null) throw const Unpaired();
    final anchor = base64.decode(saved['ik'] as String);
    final signed = base64.decode(saved['spk'] as String);
    final mine = await identity(self);
    final ephemeral = await Pair.fresh();
    final lattice = saved['pq'];
    final sealed = lattice is String && Capsule.available
        ? Capsule.seal(base64.decode(lattice))
        : null;

    final secret = await derive([
      ...List.filled(32, 0xFF),
      ...await mine.accept(signed),
      ...await ephemeral.accept(anchor),
      ...await ephemeral.accept(signed),
      ...?sealed?.secret,
    ], data: sealed == null ? 'zephyron/x3dh' : 'zephyron/pqxdh');
    final ratchet = await Pair.fresh();
    final (root, sending) = await step(secret, await ratchet.accept(signed));
    final state = Bond(
      root: root,
      mine: ratchet,
      theirs: signed,
      sending: sending,
      quantum: sealed != null,
      opening: {
        'ik': base64.encode(mine.public),
        'ek': base64.encode(ephemeral.public),
        'id': saved['id'],
        if (sealed != null) 'kem': base64.encode(sealed.cipher),
      },
    );
    await keep(self, peer, state);
    return state;
  }

  static Future<Bond> answer(
    Identity self,
    Map<String, dynamic> opening,
  ) async {
    final chosen = (await prekeys(
      self,
    )).where((item) => item['id'] == opening['id']);
    if (chosen.isEmpty) throw const Unreadable('prekey has expired');
    final remaining = Pair.fromJson(chosen.first);
    final mine = await identity(self);
    final anchor = base64.decode(opening['ik'] as String);
    final ephemeral = base64.decode(opening['ek'] as String);

    Uint8List? shared;
    final cipher = opening['kem'];
    if (cipher is String) {
      final capsule = chosen.first['kem'] as Map?;
      if (capsule == null || !Capsule.available) {
        throw const Unreadable('post-quantum key is not on this phone');
      }
      shared = Capsule.open(
        base64.decode(cipher),
        base64.decode(capsule['secret'] as String),
      );
    }

    final secret = await derive([
      ...List.filled(32, 0xFF),
      ...await remaining.accept(anchor),
      ...await mine.accept(ephemeral),
      ...await remaining.accept(ephemeral),
      ...?shared,
    ], data: shared == null ? 'zephyron/x3dh' : 'zephyron/pqxdh');
    return Bond(root: secret, mine: remaining, quantum: shared != null);
  }

  static Future<Uint8List> lock(
    Uint8List key,
    List<int> clear,
    List<int> header,
  ) async {
    final material = await derive(key, data: 'zephyron/message', length: 44);
    final box = await AesGcm.with256bits().encrypt(
      clear,
      secretKey: SecretKey(material.sublist(0, 32)),
      nonce: material.sublist(32),
      aad: header,
    );
    return Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
  }

  static Future<Uint8List> unlock(
    Uint8List key,
    Uint8List sealed,
    List<int> header,
  ) async {
    if (sealed.length < 16) throw const Unreadable('too short');
    final material = await derive(key, data: 'zephyron/message', length: 44);
    try {
      return Uint8List.fromList(
        await AesGcm.with256bits().decrypt(
          SecretBox(
            sealed.sublist(0, sealed.length - 16),
            nonce: material.sublist(32),
            mac: Mac(sealed.sublist(sealed.length - 16)),
          ),
          secretKey: SecretKey(material.sublist(0, 32)),
          aad: header,
        ),
      );
    } on SecretBoxAuthenticationError {
      throw const Unreadable('authentication failed');
    }
  }

  static Future<Map<String, dynamic>> seal(
    Identity self,
    String peer,
    List<int> clear,
  ) async {
    final key = slot(self, peer);
    final previous = locks[key] ?? Future<void>.value();
    final turn = Completer<void>();
    locks[key] = turn.future;
    await previous;
    try {
      var state = await session(self, peer);
      if (state == null) {
        if (!guide(self, peer)) throw const Unpaired();
        state = await start(self, peer);
      }
      if (state.sending == null) {
        throw const Unpaired();
      }
      final (chain, key) = move(state.sending!);
      final header = {
        'dh': base64.encode(state.mine.public),
        'pn': state.previous,
        'n': state.sent,
        if (state.opening != null) 'x3dh': state.opening,
      };
      final encoded = utf8.encode(jsonEncode(header));
      final sealed = await lock(key, pad(clear), encoded);
      state
        ..sending = chain
        ..sent += 1;
      await keep(self, peer, state);
      return {'h': header, 'c': base64.encode(sealed)};
    } finally {
      turn.complete();
    }
  }

  static Future<Uint8List> open(
    Identity self,
    String peer,
    Map<String, dynamic> envelope,
  ) async {
    final key = slot(self, peer);
    final previous = locks[key] ?? Future<void>.value();
    final turn = Completer<void>();
    locks[key] = turn.future;
    await previous;
    try {
      final header = envelope['h'];
      final body = envelope['c'];
      if (header is! Map<String, dynamic> || body is! String) {
        throw const Unreadable('malformed');
      }
      final public = base64.decode(header['dh'] as String);
      final count = header['n'] as int;
      final previous = header['pn'] as int;
      final encoded = utf8.encode(jsonEncode(header));
      final sealed = base64.decode(body);

      var state = await session(self, peer);
      final opening = header['x3dh'];
      if (opening is Map<String, dynamic> && !guide(self, peer)) {
        final known = state?.theirs;
        final same =
            known != null && equal(known, public) && state!.received > 0;
        if (state == null || !same) {
          state = await answer(self, opening);
        }
      }
      if (state == null) throw const Unreadable('no session');

      final held = state.skipped.remove('${base64.encode(public)}:$count');
      if (held != null) {
        final clear = await unlock(base64.decode(held), sealed, encoded);
        await keep(self, peer, state);
        return trim(clear);
      }

      final work = Bond.fromJson(state.toJson());
      if (work.theirs == null || !equal(work.theirs!, public)) {
        await skip(work, previous);
        work
          ..previous = work.sent
          ..sent = 0
          ..received = 0
          ..theirs = public;
        final (root, receiving) = await step(
          work.root,
          await work.mine.accept(public),
        );
        work.mine = await Pair.fresh();
        final (next, sending) = await step(
          root,
          await work.mine.accept(public),
        );
        work
          ..root = next
          ..receiving = receiving
          ..sending = sending;
      }
      await skip(work, count);
      final (chain, key) = move(work.receiving!);
      final clear = await unlock(key, sealed, encoded);
      work
        ..receiving = chain
        ..received += 1
        ..opening = null;
      await keep(self, peer, work);
      return trim(clear);
    } finally {
      turn.complete();
    }
  }

  static Future<void> skip(Bond state, int until) async {
    if (state.receiving == null) return;
    if (until - state.received > gap) throw const Unreadable('too far ahead');
    while (state.received < until) {
      final (chain, key) = move(state.receiving!);
      state.skipped['${base64.encode(state.theirs!)}:${state.received}'] =
          base64.encode(key);
      state
        ..receiving = chain
        ..received += 1;
    }
    while (state.skipped.length > cache) {
      state.skipped.remove(state.skipped.keys.first);
    }
  }

  static bool equal(List<int> alpha, List<int> beta) {
    if (alpha.length != beta.length) return false;
    for (var index = 0; index < alpha.length; index++) {
      if (alpha[index] != beta[index]) return false;
    }
    return true;
  }

  static Future<Uint8List> wrap(
    Uint8List key,
    int sequence,
    List<int> clear, {
    int? width,
  }) {
    return lock(
      key,
      pad(clear, width: width == null ? null : width + 4),
      utf8.encode('chunk:$sequence'),
    );
  }

  static Future<Uint8List> unwrap(
    Uint8List key,
    int sequence,
    Uint8List sealed,
  ) async {
    return trim(await unlock(key, sealed, utf8.encode('chunk:$sequence')));
  }
}
