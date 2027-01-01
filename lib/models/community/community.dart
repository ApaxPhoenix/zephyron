import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:zephyron/models/community/enums.dart';

class Community {
  static const int names = 48;
  static const int descriptions = 240;

  final String id;
  String name;
  String about;
  Uint8List? icon;
  Uint8List? banner;

  final Map<String, Uint8List> keys;

  String epoch;

  int rotated;

  Uint8List get key => keys[epoch]!;

  final String founder;
  final DateTime created;
  DateTime joined;
  bool pinned;

  final bool group;
  bool muted;

  bool listed;

  int updated;

  Community({
    required this.id,
    required this.name,
    required Uint8List key,
    required this.founder,
    Map<String, Uint8List>? keys,
    String? epoch,
    this.rotated = 0,
    this.about = '',
    this.icon,
    this.banner,
    DateTime? created,
    DateTime? joined,
    this.pinned = false,
    this.group = false,
    this.muted = false,
    this.listed = false,
    this.updated = 0,
  }) : keys = keys ?? {fingerprint(key): key},
       epoch = epoch ?? fingerprint(key),
       created = created ?? DateTime.now(),
       joined = joined ?? DateTime.now() {
    this.keys.putIfAbsent(this.epoch, () => key);
  }

  static String fingerprint(List<int> key) => sha256
      .convert([...utf8.encode('zephyron/key'), ...key])
      .toString()
      .substring(0, 16);

  void rekey(Uint8List secret, int at) {
    final id = fingerprint(secret);
    keys[id] = secret;
    epoch = id;
    rotated = at;
  }

  String get general => sha256
      .convert(utf8.encode('zephyron/general:$id'))
      .toString()
      .substring(0, 32);

  factory Community.from(Map<String, dynamic> row) {
    final ring = <String, Uint8List>{};
    final raw = row['keys'] as String?;
    if (raw != null && raw.isNotEmpty) {
      for (final entry in (jsonDecode(raw) as Map).entries) {
        ring[entry.key as String] = base64.decode(entry.value as String);
      }
    }
    return Community(
      id: row['id'] as String,
      keys: ring.isEmpty ? null : ring,
      epoch: row['epoch'] as String?,
      rotated: row['rotated'] as int? ?? 0,
      name: row['name'] as String? ?? '',
      about: row['about'] as String? ?? '',
      icon: switch (row['icon']) {
        final Uint8List value when value.isNotEmpty => value,
        _ => null,
      },
      banner: switch (row['banner']) {
        final Uint8List value when value.isNotEmpty => value,
        _ => null,
      },
      key: base64.decode(row['key'] as String),
      founder: row['founder'] as String? ?? '',
      created: DateTime.fromMillisecondsSinceEpoch(row['created'] as int? ?? 0),
      joined: DateTime.fromMillisecondsSinceEpoch(row['joined'] as int? ?? 0),
      pinned: (row['pinned'] as int? ?? 0) == 1,
      group: (row['grouped'] as int? ?? 0) == 1,
      listed: (row['listed'] as int? ?? 0) == 1,
      muted: (row['muted'] as int? ?? 0) == 1,
      updated: row['revised'] as int? ?? 0,
    );
  }

  Map<String, dynamic> row() => {
    'id': id,
    'name': name,
    'about': about,
    'icon': icon,
    'banner': banner,
    'key': base64.encode(key),
    'keys': jsonEncode({
      for (final entry in keys.entries) entry.key: base64.encode(entry.value),
    }),
    'epoch': epoch,
    'rotated': rotated,
    'founder': founder,
    'created': created.millisecondsSinceEpoch,
    'joined': joined.millisecondsSinceEpoch,
    'pinned': pinned ? 1 : 0,
    'grouped': group ? 1 : 0,
    'listed': listed ? 1 : 0,
    'muted': muted ? 1 : 0,
    'revised': updated,
  };
}

class Room {
  final String id;
  final String community;
  String name;
  final Space kind;
  final String author;
  final DateTime created;

  Room({
    required this.id,
    required this.community,
    required this.name,
    required this.kind,
    required this.author,
    required this.created,
  });
}

class Post {
  final String id;
  final String community;
  final String channel;
  final String author;

  final int sequence;
  final DateTime time;
  final Note note;
  final String text;
  final Map<String, dynamic> meta;

  final String frame;

  Post({
    required this.id,
    required this.community,
    required this.channel,
    required this.author,
    required this.sequence,
    required this.time,
    required this.note,
    required this.text,
    required this.frame,
    Map<String, dynamic>? meta,
  }) : meta = meta ?? {};

  factory Post.from(Map<String, dynamic> row) {
    Map<String, dynamic> remaining = {};
    final raw = row['meta'] as String?;
    if (raw != null && raw.isNotEmpty) {
      try {
        remaining = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      } catch (_) {}
    }
    return Post(
      id: row['id'] as String,
      community: row['community'] as String,
      channel: row['channel'] as String? ?? '',
      author: row['author'] as String,
      sequence: row['seq'] as int? ?? 0,
      time: DateTime.fromMillisecondsSinceEpoch(row['time'] as int? ?? 0),
      note:
          Note.values[((((row['note']) as int?) ?? 0).clamp(
            0,
            Note.values.length - 1,
          ))],
      text: row['text'] as String? ?? '',
      meta: remaining,
      frame: row['frame'] as String? ?? '',
    );
  }

  Map<String, dynamic> row() => {
    'id': id,
    'community': community,
    'channel': channel,
    'author': author,
    'seq': sequence,
    'time': time.millisecondsSinceEpoch,
    'note': note.index,
    'text': text,
    'meta': meta.isEmpty ? null : jsonEncode(meta),
    'frame': frame,
  };
}

class Member {
  final String address;
  String name;
  Uint8List? avatar;
  final DateTime since;

  Member({
    required this.address,
    required this.name,
    required this.since,
    this.avatar,
  });
}
