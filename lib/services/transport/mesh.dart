import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:isolate';
import 'dart:math';
import 'package:crypto/crypto.dart' as hashing;
import 'package:cryptography/cryptography.dart';
import 'package:ed25519_edwards/ed25519_edwards.dart' as ed25519;
import 'package:flutter/foundation.dart';
import 'package:zephyron/models/chat/enums.dart';
import 'package:zephyron/models/community/enums.dart';
import 'package:zephyron/services/transport/enums.dart';
import 'package:zephyron/models/community/community.dart';
import 'package:zephyron/models/person/identity.dart';
import 'package:zephyron/models/chat/message.dart';
import 'package:zephyron/models/person/profile.dart';
import 'package:zephyron/services/transport/broadcast.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/transport/catalog.dart';
import 'package:zephyron/services/security/ratchet.dart';
import 'package:zephyron/services/media/stage.dart';
import 'package:zephyron/services/store/ledger.dart';

class Mesh extends ChangeNotifier {
  static final Mesh instance = Mesh._();

  Mesh._();

  static const int limit = 4000;

  static const int icons = 96 * 1024;
  static const int banners = 200 * 1024;

  static const int bundle = 380 * 1024;

  static const int reach = 5;

  static const int cadence = 6;

  static int difficulty = 20;

  static Duration salt = const Duration(hours: 1);

  static const int burst = 30;

  static int blank(List<int> digest) {
    var count = 0;
    for (final byte in digest) {
      if (byte == 0) {
        count += 8;
        continue;
      }
      var mask = 0x80;
      while (mask > 0 && byte & mask == 0) {
        count += 1;
        mask >>= 1;
      }
      break;
    }
    return count;
  }

  static String labor(String community, String author, int bits) {
    for (var nonce = 0; ; nonce++) {
      final text = nonce.toRadixString(36);
      if (blank(
            hashing.sha256
                .convert(
                  utf8.encode('zephyron/join\n$community\n$author\n$text'),
                )
                .bytes,
          ) >=
          bits) {
        return text;
      }
    }
  }

  static bool proven(
    String community,
    String author,
    Object? work,
    Object? bits,
  ) {
    if (work is! String || bits is! int || bits < difficulty) return false;
    return blank(
          hashing.sha256
              .convert(utf8.encode('zephyron/join\n$community\n$author\n$work'))
              .bytes,
        ) >=
        bits;
  }

  final Map<String, Community> communities = {};
  final Map<String, List<Post>> posts = {};
  final Set<String> known = {};
  final Map<String, Standing> counts = {};

  final Map<String, Timer> rotations = {};
  int ticks = 0;

  Future<void> start() async {
    communities.clear();
    posts.clear();
    known.clear();
    counts.clear();
    for (final community in await Ledger.communities()) {
      communities[community.id] = community;
    }
    for (final post in await Ledger.posts()) {
      index(post);
    }
    notifyListeners();
  }

  void stop() {
    Stage.instance.reset();
    for (final timer in rotations.values) {
      timer.cancel();
    }
    rotations.clear();
    counts.clear();
    communities.clear();
    posts.clear();
    known.clear();
    ticks = 0;
    notifyListeners();
  }

  void index(Post post) {
    if (!known.add(post.id)) return;
    counts.remove(post.community);
    final list = posts.putIfAbsent(post.community, () => []);
    var at = list.length;
    while (at > 0 && list[at - 1].time.isAfter(post.time)) {
      at -= 1;
    }
    list.insert(at, post);
  }

  List<Room> rooms(String community) {
    final group = communities[community];
    if (group == null) return const [];
    final match = <String, Room>{
      group.general: Room(
        id: group.general,
        community: community,
        name: 'general',
        kind: Space.text,
        author: group.founder,
        created: group.created,
      ),
    };
    for (final post in posts[community] ?? const <Post>[]) {
      if (post.note != Note.channel) continue;
      final kind = Space.values.where((item) => item.name == post.meta['kind']);
      match.putIfAbsent(
        post.meta['id'] as String? ?? post.id,
        () => Room(
          id: post.meta['id'] as String? ?? post.id,
          community: community,
          name: post.text,
          kind: kind.isEmpty ? Space.text : kind.first,
          author: post.author,
          created: post.time,
        ),
      );
    }
    return match.values.toList()
      ..sort((alpha, beta) => alpha.created.compareTo(beta.created));
  }

  Standing status(String community) {
    final cache = counts[community];
    if (cache != null) return cache;
    final group = communities[community];
    final match = <String, Member>{};
    final removed = <String, DateTime>{};
    final votes = <String, Set<String>>{};
    if (group == null) {
      return counts[community] = Standing(match, removed, votes);
    }
    match[group.founder] = Member(
      address: group.founder,
      name: '',
      since: group.created,
    );

    void settle(DateTime time) {
      var changed = true;
      while (changed) {
        changed = false;
        for (final target in votes.keys.toList()) {
          final members = {
            for (final entry in match.entries)
              if (entry.key != target &&
                  (entry.key == group.founder ||
                      !entry.value.since.isAfter(time.subtract(salt))))
                entry.key,
          };
          final accepted = votes[target]!.intersection(members).length;
          if (members.isNotEmpty && accepted * 2 > members.length) {
            removed[target] = time;
            match.remove(target);
            votes.remove(target);
            for (final ballots in votes.values) {
              ballots.remove(target);
            }
            changed = true;
          }
        }
      }
    }

    for (final post in posts[community] ?? const <Post>[]) {
      switch (post.note) {
        case Note.join:
          if (removed.containsKey(post.author)) continue;
          if (post.author != group.founder &&
              !proven(
                community,
                post.author,
                post.meta['work'],
                post.meta['bits'],
              )) {
            continue;
          }
          final avatar = post.meta['avatar'];
          final image = avatar is String && avatar.isNotEmpty
              ? base64.decode(avatar)
              : null;
          final existing = match[post.author];
          if (existing == null) {
            match[post.author] = Member(
              address: post.author,
              name: post.text,
              since: post.time,
              avatar: image,
            );
          } else {
            existing.name = post.text;
            if (image != null) existing.avatar = image;
          }
        case Note.vote:
          final target = post.meta['target'];
          if (target is! String || target == post.author) continue;
          if (!match.containsKey(post.author) || !match.containsKey(target)) {
            continue;
          }
          final ballots = votes.putIfAbsent(target, () => {});
          if (post.meta['withdraw'] == true) {
            ballots.remove(post.author);
          } else {
            ballots.add(post.author);
          }
          if (ballots.isEmpty) votes.remove(target);
          settle(post.time);
        default:
          break;
      }
    }
    return counts[community] = Standing(match, removed, votes);
  }

  List<Member> members(String community) {
    final group = communities[community];
    if (group == null) return const [];
    return status(community).members.values.toList()..sort((alpha, beta) {
      if (alpha.address == group.founder) return -1;
      if (beta.address == group.founder) return 1;
      return alpha.since.compareTo(beta.since);
    });
  }

  bool member(String community, String address) =>
      status(community).members.containsKey(address);

  Map<String, DateTime> removed(String community) => status(community).removed;

  Map<String, Set<String>> ballots(String community) => status(community).votes;

  int needed(String community, String target) {
    return status(
              community,
            ).members.keys.where((item) => item != target).length ~/
            2 +
        1;
  }

  String called(String community, String address) {
    if (address == Courier.instance.self?.address) {
      return Courier.instance.me.name.isEmpty
          ? 'You'
          : Courier.instance.me.name;
    }
    final trustee = Courier.instance.roster[address];
    if (trustee != null && trustee.label != trustee.short) return trustee.label;
    final known = members(community).where((item) => item.address == address);
    if (known.isNotEmpty && known.first.name.isNotEmpty) {
      return known.first.name;
    }
    return address.substring(0, 10);
  }

  List<Post> messages(String community, String channel) {
    final output = removed(community);
    return [
      for (final post in posts[community] ?? const <Post>[])
        if (post.note == Note.text &&
            post.channel == channel &&
            (output[post.author]?.isAfter(post.time) ?? true) &&
            Courier.instance.roster[post.author]?.blocked != true)
          post,
    ];
  }

  Post? latest(String community) {
    for (final post in (posts[community] ?? const <Post>[]).reversed) {
      if (post.note == Note.text) return post;
    }
    return null;
  }

  List<Community> sort({bool groups = false}) {
    return communities.values.where((item) => item.group == groups).toList()
      ..sort((alpha, beta) {
        if (alpha.pinned != beta.pinned) return alpha.pinned ? -1 : 1;
        return active(beta).compareTo(active(alpha));
      });
  }

  DateTime active(Community group) => latest(group.id)?.time ?? group.joined;

  List<Community> groups() => sort(groups: true);

  Map<String, int> clock(String community) {
    final seen = <String, Set<int>>{};
    for (final post in posts[community] ?? const <Post>[]) {
      seen.putIfAbsent(post.author, () => {}).add(post.sequence);
    }
    return {
      for (final entry in seen.entries)
        entry.key: () {
          var top = 0;
          while (entry.value.contains(top + 1)) {
            top += 1;
          }
          return top;
        }(),
    };
  }

  static Uint8List canonical(Map<String, dynamic> frame) => Uint8List.fromList(
    utf8.encode(
      [
        'zephyron/post',
        frame['c'],
        frame['i'],
        frame['a'],
        frame['s'],
        frame['t'],
        if (frame['e'] != null) frame['e'],
        frame['x'],
      ].join('\n'),
    ),
  );

  Future<Map<String, dynamic>> compose(
    Community community, {
    required String channel,
    required Note note,
    String text = '',
    Map<String, dynamic> meta = const {},
  }) async {
    final self = Courier.instance.self!;
    if (note == Note.join &&
        meta['work'] == null &&
        community.founder != self.address) {
      meta = {
        ...meta,
        'work': labor(community.id, self.address, difficulty),
        'bits': difficulty,
      };
    }
    final mine = (posts[community.id] ?? const <Post>[])
        .where((post) => post.author == self.address)
        .fold<int>(0, (top, post) => max(top, post.sequence));
    final frame = <String, dynamic>{
      'c': community.id,
      'i': Courier.token(),
      'a': self.address,
      'k': self.public,
      's': mine + 1,
      't': DateTime.now().millisecondsSinceEpoch,
      'e': community.epoch,
    };
    final keys = await Ratchet.derive(
      community.key,
      data: 'zephyron/post:${frame['i'] as String}',
      length: 44,
    );
    final box = await AesGcm.with256bits().encrypt(
      Ratchet.pad(
        utf8.encode(
          jsonEncode({'ch': channel, 'n': note.name, 'tx': text, 'm': meta}),
        ),
      ),
      secretKey: SecretKey(keys.sublist(0, 32)),
      nonce: keys.sublist(32),
      aad: (utf8.encode(
        [
          frame['c'],
          frame['i'],
          frame['a'],
          frame['s'],
          frame['t'],
          if (frame['e'] != null) frame['e'],
        ].join('\n'),
      )),
    );
    frame['x'] = base64.encode([...box.cipherText, ...box.mac.bytes]);
    frame['g'] = Courier.encode(
      ed25519.sign(Courier.instance.secret!, canonical(frame)),
    );
    return frame;
  }

  Future<Post?> verify(Map<String, dynamic> frame) async {
    try {
      final community = communities[frame['c']];
      if (community == null) return null;
      final id = frame['i'];
      final author = frame['a'];
      final sequence = frame['s'];
      final time = frame['t'];
      final sealed = frame['x'];
      if (id is! String ||
          author is! String ||
          sequence is! int ||
          sequence < 1) {
        return null;
      }
      if (time is! int || sealed is! String) return null;
      final key = Courier.decode(frame['k'] as String);
      if (key.length != 32) return null;
      if (Identity.onion(key) != author && Identity.legacy(key) != author) {
        return null;
      }
      if (!ed25519.verify(
        ed25519.PublicKey(key),
        canonical(frame),
        Courier.decode(frame['g'] as String),
      )) {
        return null;
      }

      final bytes = base64.decode(sealed);
      if (bytes.length < 16) return null;
      final epoch = frame['e'];
      final options = epoch is String
          ? [?community.keys[epoch]]
          : community.keys.values.toList();
      List<int>? clear;
      for (final secret in options) {
        try {
          final keys = await Ratchet.derive(
            secret,
            data: 'zephyron/post:$id',
            length: 44,
          );
          clear = await AesGcm.with256bits().decrypt(
            SecretBox(
              bytes.sublist(0, bytes.length - 16),
              nonce: keys.sublist(32),
              mac: Mac(bytes.sublist(bytes.length - 16)),
            ),
            secretKey: SecretKey(keys.sublist(0, 32)),
            aad: (utf8.encode(
              [
                frame['c'],
                frame['i'],
                frame['a'],
                frame['s'],
                frame['t'],
                if (frame['e'] != null) frame['e'],
              ].join('\n'),
            )),
          );
          break;
        } on SecretBoxAuthenticationError {
          continue;
        }
      }
      if (clear == null) return null;
      final body =
          jsonDecode(utf8.decode(Ratchet.trim(Uint8List.fromList(clear))))
              as Map<String, dynamic>;
      final note = Note.values.where((item) => item.name == body['n']);
      if (note.isEmpty) return null;
      final text = Profile.clip(body['tx'], limit);
      final meta = body['m'] is Map
          ? Map<String, dynamic>.from(body['m'] as Map)
          : <String, dynamic>{};
      final now = DateTime.now();
      final stamp = DateTime.fromMillisecondsSinceEpoch(time);
      return Post(
        id: id,
        community: community.id,
        channel: '${body['ch'] ?? ''}',
        author: Identity.onion(key),
        sequence: sequence,
        time: stamp.isAfter(now) ? now : stamp,
        note: note.first,
        text: text,
        meta: meta,
        frame: jsonEncode(frame),
      );
    } catch (_) {
      return null;
    }
  }

  Future<bool> accept(Post post) async {
    if (known.contains(post.id)) return false;
    final groups = (posts[post.community] ?? const <Post>[])
        .where(
          (other) =>
              other.author == post.author &&
              other.time.difference(post.time).abs() <
                  const Duration(minutes: 1),
        )
        .length;
    if (groups >= burst) {
      known.add(post.id);
      return false;
    }
    final previous = removed(post.community).keys.toSet();
    if (!await Ledger.publish(post)) {
      known.add(post.id);
      return false;
    }
    index(post);
    if (post.note == Note.about) {
      revising:
      {
        final group = communities[post.community];
        if (group == null) break revising;
        final stamp = post.time.millisecondsSinceEpoch;
        if (stamp < group.updated) break revising;
        final name = post.meta['name'];
        final about = post.meta['about'];
        final icon = post.meta['icon'];
        final banner = post.meta['banner'];
        if (name is String && name.trim().isNotEmpty) {
          group.name = Profile.clip(name, Community.names);
        }
        if (about is String) {
          group.about = Profile.clip(about, Community.descriptions);
        }
        if (icon is String) {
          final bytes = icon.isEmpty ? null : base64.decode(icon);
          if ((bytes?.length ?? 0) <= icons) group.icon = bytes;
        }
        if (banner is String) {
          final bytes = banner.isEmpty ? null : base64.decode(banner);
          if ((bytes?.length ?? 0) <= banners) group.banner = bytes;
        }
        group.updated = stamp;
        await Ledger.gather(group);
      }
    }
    if (post.note == Note.vote) {
      if (removed(
        post.community,
      ).keys.toSet().difference(previous).isNotEmpty) {
        settle(post);
      }
    }
    notifyListeners();
    return true;
  }

  void settle(Post decide) {
    final group = communities[decide.community];
    if (group == null || group.rotated > decide.time.millisecondsSinceEpoch) {
      return;
    }
    if (decide.author == Courier.instance.self?.address) {
      unawaited(rotate(group));
      return;
    }
    rotations[group.id]?.cancel();
    rotations[group.id] = Timer(
      Duration(seconds: 20 + Random.secure().nextInt(70)),
      () {
        rotations.remove(group.id);
        if (group.rotated <=
            removed(group.id).values.fold<int>(
              0,
              (top, time) => max(top, time.millisecondsSinceEpoch),
            )) {
          unawaited(rotate(group));
        }
      },
    );
  }

  Future<void> rotate(Community group) async {
    group.rekey(Ratchet.random(32), DateTime.now().millisecondsSinceEpoch);
    await Ledger.gather(group);
    notifyListeners();
    final self = Courier.instance.self?.address;
    for (final peer in members(group.id).map((item) => item.address)) {
      if (peer == self) continue;
      unawaited(share(group, peer, group.epoch));
    }
  }

  Future<void> share(Community group, String peer, String id) async {
    final secret = group.keys[id];
    if (secret == null || !member(group.id, peer)) return;
    try {
      final channel = await Courier.instance.dial(peer);
      final sealed = await Courier.instance.whisper(
        peer,
        channel,
        utf8.encode(
          jsonEncode({
            'id': id,
            'key': base64.encode(secret),
            'at': id == group.epoch ? group.rotated : 0,
          }),
        ),
      );
      send(channel, peer, {'op': 'rekey', 'c': group.id, 'k': sealed});
    } catch (error) {
      developer.log(
        'Could not hand a community key to a member yet',
        name: 'Mesh.hand',
        level: 800,
        error: error,
      );
    }
  }

  Future<void> vote(
    Community community,
    String target, {
    bool revoke = false,
  }) => publish(
    community,
    channel: community.general,
    note: Note.vote,
    meta: {'target': target, if (revoke) 'withdraw': true},
  );

  Future<Post> publish(
    Community community, {
    required String channel,
    required Note note,
    String text = '',
    Map<String, dynamic> meta = const {},
  }) async {
    final frame = await compose(
      community,
      channel: channel,
      note: note,
      text: text,
      meta: meta,
    );
    final post = (await verify(frame))!;
    await accept(post);
    unawaited(push(community, [frame]));
    return post;
  }

  Map<String, dynamic> introduction(String? by) {
    final avatar = Courier.instance.me.avatar;
    return {
      'by': ?by,
      if (avatar != null && avatar.length <= icons)
        'avatar': base64.encode(avatar),
    };
  }

  Future<Community> create({
    required String name,
    String about = '',
    Uint8List? icon,
    Uint8List? banner,
    bool group = false,
  }) async {
    final self = Courier.instance.self!;
    final community = Community(
      id: Courier.token(),
      name: Profile.clip(name, Community.names),
      about: Profile.clip(about, Community.descriptions),
      key: Ratchet.random(32),
      founder: self.address,
      icon: icon,
      banner: banner,
      group: group,
    );
    communities[community.id] = community;
    await Ledger.gather(community);
    await publish(
      community,
      channel: community.general,
      note: Note.join,
      text: Courier.instance.me.name,
      meta: introduction(null),
    );
    await label(
      community,
      name: community.name,
      about: community.about,
      icon: icon,
      banner: banner,
    );
    notifyListeners();
    return community;
  }

  Future<void> label(
    Community community, {
    String? name,
    String? about,
    Uint8List? icon,
    Uint8List? banner,
    bool plain = false,
    bool slim = false,
  }) async {
    await publish(
      community,
      channel: community.general,
      note: Note.about,
      meta: {
        'name': ?name,
        'about': ?about,
        'icon': ?(plain
            ? ''
            : icon == null
            ? null
            : base64.encode(icon)),
      },
    );
    if (banner != null || slim) {
      await publish(
        community,
        channel: community.general,
        note: Note.about,
        meta: {'banner': slim ? '' : base64.encode(banner!)},
      );
    }
  }

  Future<Room> channel(Community community, String name, Space kind) async {
    final id = Courier.token();
    final clean = Profile.clip(
      name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '-'),
      32,
    );
    final created = await publish(
      community,
      channel: id,
      note: Note.channel,
      text: clean.isEmpty ? 'channel' : clean,
      meta: {'id': id, 'kind': kind.name},
    );
    return rooms(community.id).firstWhere((room) => room.id == created.channel);
  }

  Future<void> say(Community community, String channel, String text) async {
    final body = text.trim();
    if (body.isEmpty) return;
    for (var at = 0; at < body.length; at += limit) {
      await publish(
        community,
        channel: channel,
        note: Note.text,
        text: body.substring(at, min(at + limit, body.length)),
      );
    }
  }

  Map<String, dynamic> invitation(Community community) => {
    'community': community.id,
    'name': community.name,
    'about': community.about,
    'key': base64.encode(community.key),
    'keys': {
      for (final entry in community.keys.entries)
        entry.key: base64.encode(entry.value),
    },
    'founder': community.founder,
    'created': community.created.millisecondsSinceEpoch,
    if (community.group) 'group': true,
  };

  Future<void> invite(Community community, String peer) async {
    await Courier.instance.grant(peer);
    await Courier.instance.queue(
      Message(
        id: Courier.token(),
        peer: peer,
        mine: true,
        kind: Kind.invite,
        text: '',
        time: DateTime.now(),
        meta: invitation(community),
      ),
    );
    unawaited(Courier.instance.flush(peer));
  }

  static Map<String, dynamic>? valid(Map<String, dynamic> meta, String from) {
    final id = meta['community'];
    final key = meta['key'];
    final founder = Identity.restore('${meta['founder'] ?? ''}'.toLowerCase());
    final created = meta['created'];
    if (id is! String || !RegExp(r'^[0-9a-f]{32}$').hasMatch(id)) return null;
    if (key is! String || created is! int || !Identity.valid(founder)) {
      return null;
    }
    final ring = <String, String>{};
    try {
      if (base64.decode(key).length != 32) return null;
      final keys = meta['keys'];
      if (keys is Map) {
        for (final entry in keys.entries.take(64)) {
          final secret = base64.decode(entry.value as String);
          if (secret.length == 32 &&
              Community.fingerprint(secret) == entry.key) {
            ring[entry.key as String] = entry.value as String;
          }
        }
      }
    } catch (_) {
      return null;
    }
    return {
      'keys': ring,
      'community': id,
      'name': Profile.clip(meta['name'], Community.names),
      'about': Profile.clip(meta['about'], Community.descriptions),
      'key': key,
      'founder': founder,
      'created': created,
      'group': meta['group'] == true,
      'by': from,
    };
  }

  Future<Community?> join(Map<String, dynamic> invitation) async {
    final id = invitation['community'] as String;
    final existing = communities[id];
    if (existing != null) return existing;
    final current = base64.decode(invitation['key'] as String);
    final community = Community(
      id: id,
      name: invitation['name'] as String? ?? 'Community',
      about: invitation['about'] as String? ?? '',
      key: current,
      keys: {
        ...(<String, Uint8List>{
          for (final entry in (invitation['keys'] as Map? ?? const {}).entries)
            entry.key as String: base64.decode(entry.value as String),
        }),
        Community.fingerprint(current): current,
      },
      epoch: Community.fingerprint(current),
      founder: invitation['founder'] as String,
      created: DateTime.fromMillisecondsSinceEpoch(
        invitation['created'] as int,
      ),
      group: invitation['group'] == true,
    );
    communities[id] = community;
    await Ledger.gather(community);
    final by = invitation['by'] as String?;
    final self = Courier.instance.self!.address;
    final bits = difficulty;
    final work = await Isolate.run(() => labor(id, self, bits));
    await publish(
      community,
      channel: community.general,
      note: Note.join,
      text: Courier.instance.me.name,
      meta: {...introduction(by), 'work': work, 'bits': bits},
    );
    if (by != null) unawaited(sync(community, by));
    notifyListeners();
    return community;
  }

  Future<void> leave(String id) async {
    rotations.remove(id)?.cancel();
    counts.remove(id);
    communities.remove(id);
    for (final post in posts.remove(id) ?? const <Post>[]) {
      known.remove(post.id);
    }
    await Ledger.disband(id);
    notifyListeners();
    unawaited(Catalog.instance.update());
  }

  Future<void> update(Community community) async {
    await Ledger.gather(community);
    notifyListeners();
  }

  Map<String, dynamic>? proof(String community) {
    final self = Courier.instance.self?.address;
    for (final post in posts[community] ?? const <Post>[]) {
      if (post.note == Note.join && post.author == self) {
        return jsonDecode(post.frame) as Map<String, dynamic>;
      }
    }
    return null;
  }

  void send(Channel channel, String peer, Map<String, dynamic> body) {
    channel.send(
      Courier.instance.seal(Signal.mesh, peer, body: jsonEncode(body)),
    );
  }

  Future<void> sync(
    Community community,
    String peer, {
    bool reply = false,
  }) async {
    try {
      send(await Courier.instance.dial(peer), peer, {
        'op': 'have',
        'c': community.id,
        'clock': clock(community.id),
        'keys': community.keys.keys.toList(),
        'proof': proof(community.id),
        'reply': reply,
      });
    } catch (_) {}
  }

  Future<void> push(
    Community community,
    List<Map<String, dynamic>> frames,
  ) async {
    final self = Courier.instance.self?.address;
    final others =
        members(community.id)
            .map((item) => item.address)
            .where((address) => address != self)
            .where(
              (address) => Courier.instance.roster[address]?.blocked != true,
            )
            .toList()
          ..shuffle();
    final open = others
        .where((address) => Courier.instance.channels[address]?.active == true)
        .toSet();
    for (final peer in {
      ...open,
      ...others.where((address) => !open.contains(address)).take(reach),
    }) {
      try {
        await Courier.wait();
        send(await Courier.instance.dial(peer), peer, {
          'op': 'posts',
          'c': community.id,
          'items': frames,
        });
      } catch (_) {}
    }
  }

  void greet(String peer) {
    for (final community in communities.values) {
      if (member(community.id, peer)) unawaited(sync(community, peer));
    }
  }

  void pulse() {
    ticks += 1;
    if (ticks % cadence != 0) return;
    final self = Courier.instance.self?.address;
    for (final community in communities.values) {
      final others =
          members(community.id)
              .map((item) => item.address)
              .where((address) => address != self)
              .where(
                (address) => Courier.instance.roster[address]?.blocked != true,
              )
              .toList()
            ..shuffle();
      for (final peer in others.take(2)) {
        unawaited(sync(community, peer));
      }
    }
  }

  Future<void> receive(String from, Channel channel, String body) async {
    final data = jsonDecode(body);
    if (data is! Map<String, dynamic>) return;
    final community = communities[data['c']];
    if (community == null) return;

    switch (data['op']) {
      case 'fetch' || 'piece':
        await Broadcast.instance.receive(from, channel, community, data);
      case 'room' || 'voice':
        await Stage.instance.receive(from, channel, community, data);
      case 'have':
        final proof = data['proof'];
        if (proof is Map<String, dynamic>) {
          final post = await verify(proof);
          if (post != null && post.author == from && post.note == Note.join) {
            await accept(post);
          }
        }
        if (!member(community.id, from)) return;
        final held = data['keys'];
        if (held is List) {
          for (final id in community.keys.keys) {
            if (!held.contains(id)) unawaited(share(community, from, id));
          }
        }
        final theirs = <String, int>{};
        final raw = data['clock'];
        if (raw is Map) {
          for (final entry in raw.entries) {
            if (entry.key is String && entry.value is int) {
              theirs[entry.key as String] = entry.value as int;
            }
          }
        }
        final missing = [
          for (final post in posts[community.id] ?? const <Post>[])
            if (post.sequence > (theirs[post.author] ?? 0)) post,
        ]..sort((alpha, beta) => alpha.sequence.compareTo(beta.sequence));
        var batch = <Map<String, dynamic>>[];
        var size = 0;
        for (final post in missing) {
          if (size + post.frame.length > bundle && batch.isNotEmpty) {
            send(channel, from, {
              'op': 'posts',
              'c': community.id,
              'items': batch,
            });
            batch = [];
            size = 0;
          }
          batch.add(jsonDecode(post.frame) as Map<String, dynamic>);
          size += post.frame.length;
        }
        if (batch.isNotEmpty) {
          send(channel, from, {
            'op': 'posts',
            'c': community.id,
            'items': batch,
          });
        }
        final mine = clock(community.id);
        final behind = theirs.entries.any(
          (entry) => entry.value > (mine[entry.key] ?? 0),
        );
        if (behind && data['reply'] != true) {
          send(channel, from, {
            'op': 'have',
            'c': community.id,
            'clock': mine,
            'keys': community.keys.keys.toList(),
            'reply': true,
          });
        }
      case 'rekey':
        if (!member(community.id, from)) return;
        final sealed = data['k'];
        if (sealed is! String) return;
        final inner = await Courier.instance.show(from, channel, sealed);
        if (inner == null) return;
        final input = jsonDecode(inner) as Map;
        final secret = base64.decode(input['key'] as String);
        final id = input['id'];
        final at = input['at'];
        if (secret.length != 32 || id != Community.fingerprint(secret)) return;
        if (community.keys.containsKey(id)) return;
        community.keys[id as String] = secret;
        if (at is int && at > community.rotated) {
          community
            ..epoch = id
            ..rotated = at;
          rotations.remove(community.id)?.cancel();
        }
        await Ledger.gather(community);
        notifyListeners();
      case 'posts':
        final items = data['items'];
        if (items is! List) return;
        final fresh = <Map<String, dynamic>>[];
        for (final item in items.take(500)) {
          if (item is! Map<String, dynamic>) continue;
          final post = await verify(item);
          if (post != null && await accept(post)) fresh.add(item);
        }
        if (fresh.isNotEmpty) {
          developer.log(
            'Received ${fresh.length} new community posts from a member',
            name: 'Mesh.receive',
            level: 500,
          );
        }
    }
  }
}

class Standing {
  final Map<String, Member> members;
  final Map<String, DateTime> removed;
  final Map<String, Set<String>> votes;

  const Standing(this.members, this.removed, this.votes);
}
