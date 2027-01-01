import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as hashing;
import 'package:flutter/foundation.dart';
import 'package:zephyron/models/community/enums.dart';
import 'package:zephyron/models/community/community.dart';
import 'package:zephyron/models/person/profile.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/security/locker.dart';
import 'package:zephyron/services/transport/mesh.dart';
import 'package:zephyron/services/security/ratchet.dart';
import 'package:zephyron/services/store/ledger.dart';

class Broadcast extends ChangeNotifier {
  static final Broadcast instance = Broadcast._();

  Broadcast._();

  static const int limit = 50 * 1024 * 1024;

  static const int piece = 48 * 1024;

  static const int window = 4;

  final Map<String, double> progress = {};
  final Map<String, Completer<Map<String, dynamic>>> pending = {};

  List<Post> episodes(String community, String channel) => [
    for (final post in Mesh.instance.posts[community] ?? const <Post>[])
      if (post.note == Note.episode &&
          post.channel == channel &&
          Courier.instance.roster[post.author]?.blocked != true)
        post,
  ].reversed.toList();

  static String blob(Post post) => post.meta['blob'] as String? ?? '';

  Future<bool> held(String blob) async =>
      await Ledger.read('blob:$blob') != null;

  Future<Uint8List> audio(String blob) async {
    final sealed = await Ledger.read('blob:$blob');
    if (sealed == null) throw StateError('Episode is not on this phone');
    return Locker.read(blob, sealed);
  }

  static Future<Uint8List> key(Community community, String blob) =>
      Ratchet.derive(community.key, data: 'zephyron/blob:$blob');

  Future<Post> publish(
    Community community,
    String channel, {
    required Uint8List bytes,
    required String title,
    String about = '',
    Duration duration = Duration.zero,
    String mime = 'audio/mp4',
  }) async {
    if (bytes.length > limit) {
      throw const FormatException('Episodes are limited to 50 MB.');
    }
    final id = Courier.token();
    final sealed = await Locker.write(id, bytes);
    await Ledger.write('blob:$id', sealed);
    return Mesh.instance.publish(
      community,
      channel: channel,
      note: Note.episode,
      text: Profile.clip(title, 120),
      meta: {
        'blob': id,
        'size': bytes.length,
        'sha': sealed['sha'],
        'duration': duration.inMilliseconds,
        'mime': mime,
        'about': Profile.clip(about, 1000),
      },
    );
  }

  Future<void> fetch(Community community, Post post) async {
    final id = blob(post);
    final size = post.meta['size'];
    final checksum = post.meta['sha'];
    if (id.isEmpty || size is! int || size <= 0 || size > limit) return;
    if (checksum is! String || progress.containsKey(id) || await held(id)) {
      return;
    }

    final total = (size + piece - 1) ~/ piece;
    final chunks = List<Uint8List?>.filled(total, null);
    progress[id] = 0;
    notifyListeners();
    final self = Courier.instance.self?.address;
    final options = [
      post.author,
      ...(Mesh.instance
          .members(community.id)
          .map((item) => item.address)
          .toList()
        ..shuffle()),
    ].where((address) => address != self).toSet().toList();

    try {
      for (final source in options) {
        try {
          final channel = await Courier.instance.dial(source);
          var next = chunks.indexWhere((chunk) => chunk == null);
          while (next != -1) {
            final batch = <int>[
              for (
                var sequence = next;
                sequence < total && sequence < next + window;
                sequence++
              )
                if (chunks[sequence] == null) sequence,
            ];
            final answers = await Future.wait(
              batch.map(
                (sequence) => ask(community, channel, source, id, sequence),
              ),
            );
            final secret = await key(community, id);
            for (var index = 0; index < batch.length; index++) {
              final reply = answers[index];
              if (reply['missing'] == true) throw StateError('missing');
              final data = reply['d'];
              if (data is! String) throw StateError('malformed');
              chunks[batch[index]] = await Ratchet.unwrap(
                secret,
                batch[index],
                base64.decode(data),
              );
            }
            progress[id] =
                chunks.where((chunk) => chunk != null).length / total;
            notifyListeners();
            next = chunks.indexWhere((chunk) => chunk == null);
          }
          break;
        } catch (error) {
          developer.log(
            'A member could not serve an episode piece, trying the next one',
            name: 'Broadcast.download',
            level: 800,
            error: error,
          );
        }
      }

      if (chunks.any((chunk) => chunk == null)) return;
      final builder = BytesBuilder(copy: false);
      for (final chunk in chunks) {
        builder.add(chunk!);
      }
      final bytes = builder.takeBytes();
      if (bytes.length != size ||
          hashing.sha256.convert(bytes).toString() != checksum) {
        return;
      }
      await Ledger.write('blob:$id', await Locker.write(id, bytes));
    } finally {
      progress.remove(id);
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> ask(
    Community community,
    Channel channel,
    String peer,
    String blob,
    int sequence,
  ) {
    final slot = '$peer:$blob:$sequence';
    final waiter = pending[slot] ??= Completer<Map<String, dynamic>>();
    Mesh.instance.send(channel, peer, {
      'op': 'fetch',
      'c': community.id,
      'b': blob,
      's': sequence,
    });
    return waiter.future
        .timeout(const Duration(seconds: 45))
        .whenComplete(() => pending.remove(slot));
  }

  Future<void> receive(
    String from,
    Channel channel,
    Community community,
    Map<String, dynamic> data,
  ) async {
    final id = data['b'];
    final sequence = data['s'];
    if (id is! String || sequence is! int || sequence < 0) return;
    switch (data['op']) {
      case 'fetch':
        if (!Mesh.instance.member(community.id, from)) return;
        final reply = <String, dynamic>{
          'op': 'piece',
          'c': community.id,
          'b': id,
          's': sequence,
        };
        try {
          final bytes = await audio(id);
          final start = sequence * piece;
          if (start >= bytes.length) throw RangeError('past the end');
          final slice = bytes.sublist(start, min(start + piece, bytes.length));
          reply['d'] = base64.encode(
            await Ratchet.wrap(
              await key(community, id),
              sequence,
              slice,
              width: piece,
            ),
          );
        } catch (_) {
          reply['missing'] = true;
        }
        Mesh.instance.send(channel, from, reply);
      case 'piece':
        final waiter = pending.remove('$from:$id:$sequence');
        if (waiter != null && !waiter.isCompleted) waiter.complete(data);
    }
  }
}
