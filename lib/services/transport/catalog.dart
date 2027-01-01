import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:isolate';
import 'dart:math';
import 'package:crypto/crypto.dart' as hashing;
import 'package:ed25519_edwards/ed25519_edwards.dart' as ed25519;
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:zephyron/models/community/enums.dart';
import 'package:zephyron/services/transport/enums.dart';
import 'package:zephyron/models/community/community.dart';
import 'package:zephyron/models/person/identity.dart';
import 'package:zephyron/models/community/listing.dart';
import 'package:zephyron/models/person/profile.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/transport/mesh.dart';
import 'package:zephyron/services/store/ledger.dart';

typedef Draft = ({
  String name,
  String about,
  Uint8List? picture,
  int members,
  Map<String, dynamic> invitation,
});

class Catalog extends ChangeNotifier {
  static final Catalog instance = Catalog._();

  Catalog._();

  static int difficulty = 20;

  static const Duration duration = Duration(days: 14);

  static const Duration renewal = Duration(days: 3);

  static const int limit = 600;

  static const int share = 5;

  static const int pictures = 24 * 1024;

  static const int frames = 40 * 1024;

  static const int bundle = 380 * 1024;
  static const int batch = 200;

  static const int cadence = 9;

  final Map<String, Listing> listings = {};

  final Set<String> hidden = {};
  final Expando<Uint8List> thumbs = Expando();
  final Map<String, String> labors = {};
  Future<void> renewing = Future.value();
  int ticks = 0;

  Future<void> start() async {
    listings.clear();
    hidden.clear();
    await Ledger.prune('listings', DateTime.now().subtract(duration));
    for (final frame in await Ledger.listings()) {
      final listing = check(
        jsonDecode(frame) as Map<String, dynamic>,
        saved: true,
      );
      if (listing != null) listings[listing.id] = listing;
    }
    final names = (await Ledger.read('catalog'))?['hidden'];
    if (names is List) hidden.addAll(names.whereType<String>());
    notifyListeners();
    unawaited(update());
  }

  void stop() {
    listings.clear();
    hidden.clear();
    labors.clear();
    ticks = 0;
    notifyListeners();
  }

  bool expired(Listing listing) =>
      DateTime.now().difference(listing.time) > duration;

  List<Listing> list(Shelf shelf) {
    final self = Courier.instance.self?.address;
    return listings.values
        .where((item) => item.shelf == shelf && !item.gone && !expired(item))
        .where((item) => !(shelf == Shelf.person && item.subject == self))
        .where((item) => !hidden.contains(item.id))
        .where((item) => Courier.instance.roster[item.author]?.blocked != true)
        .toList()
      ..sort((alpha, beta) => beta.time.compareTo(alpha.time));
  }

  Listing? listing(Community community) {
    final match =
        listings[Listing.key(Shelf.community, community.id, community.founder)];
    return match == null || match.gone || expired(match) ? null : match;
  }

  static String labor(String shelf, String subject, String author, int bits) {
    for (var nonce = 0; ; nonce++) {
      final text = nonce.toRadixString(36);
      if (Mesh.blank(
            hashing.sha256
                .convert(
                  utf8.encode(
                    'zephyron/listing\n$shelf\n$subject\n$author\n$text',
                  ),
                )
                .bytes,
          ) >=
          bits) {
        return text;
      }
    }
  }

  static Object? sort(Object? value) => switch (value) {
    Map() => {
      for (final key in value.keys.map((item) => '$item').toList()..sort())
        key: sort(value[key]),
    },
    List() => [for (final item in value) sort(item)],
    _ => value,
  };

  static Uint8List canonical(Map<String, dynamic> frame) => Uint8List.fromList(
    utf8.encode(
      'zephyron/listing\n${jsonEncode(sort({...frame}..remove('g')))}',
    ),
  );

  Future<Map<String, dynamic>> compose(
    Shelf shelf,
    String subject, {
    String name = '',
    String about = '',
    Uint8List? image,
    int members = 0,
    Map<String, dynamic> invitation = const {},
    bool gone = false,
  }) async {
    final self = Courier.instance.self!;
    final kind = shelf.name;
    final author = self.address;
    final bits = difficulty;
    final cache = '$kind:$subject:$author:$bits';
    final work =
        labors[cache] ??
        await Isolate.run<String>(() => labor(kind, subject, author, bits));
    labors[cache] = work;
    final held = listings[Listing.key(shelf, subject, author)];
    final frame = <String, dynamic>{
      'h': kind,
      's': subject,
      'a': author,
      'k': self.public,
      't': max(
        DateTime.now().millisecondsSinceEpoch,
        (held?.time.millisecondsSinceEpoch ?? 0) + 1,
      ),
      if (gone)
        'd': true
      else ...{
        'n': name,
        'b': about,
        if (image != null) 'p': base64.encode(image),
        if (shelf == Shelf.community) ...{'m': members, 'j': invitation},
      },
      'w': work,
      'z': bits,
    };
    frame['g'] = Courier.encode(
      ed25519.sign(Courier.instance.secret!, canonical(frame)),
    );
    return frame;
  }

  static Listing? check(Map<String, dynamic> frame, {bool saved = false}) {
    try {
      final groups = Shelf.values.where((item) => item.name == frame['h']);
      final subject = frame['s'];
      final author = frame['a'];
      final time = frame['t'];
      if (groups.isEmpty || subject is! String || author is! String) {
        return null;
      }
      if (time is! int || !Identity.valid(author)) return null;
      final shelf = groups.first;
      final community = shelf == Shelf.community;
      if (community
          ? !RegExp(r'^[0-9a-f]{32}$').hasMatch(subject)
          : subject != author) {
        return null;
      }
      final now = DateTime.now();
      final stamp = DateTime.fromMillisecondsSinceEpoch(time);
      if (stamp.isAfter(now.add(const Duration(hours: 1))) ||
          now.difference(stamp) > duration) {
        return null;
      }
      if (!saved) {
        if (jsonEncode(frame).length > frames) return null;
        final key = Courier.decode(frame['k'] as String);
        if (key.length != 32 || Identity.onion(key) != author) return null;
        final work = frame['w'];
        final bits = frame['z'];
        if (work is! String || bits is! int || bits < difficulty) return null;
        if (Mesh.blank(
              hashing.sha256
                  .convert(
                    utf8.encode(
                      'zephyron/listing\n${shelf.name}\n$subject\n$author\n$work',
                    ),
                  )
                  .bytes,
            ) <
            bits) {
          return null;
        }
        if (!ed25519.verify(
          ed25519.PublicKey(key),
          canonical(frame),
          Courier.decode(frame['g'] as String),
        )) {
          return null;
        }
      }
      if (frame['d'] == true) {
        return Listing(
          shelf: shelf,
          subject: subject,
          author: author,
          time: stamp,
          frame: frame,
          gone: true,
        );
      }
      final name = Profile.clip(
        frame['n'],
        community ? Community.names : Profile.names,
      );
      final about = Profile.clip(
        frame['b'],
        community ? Community.descriptions : Profile.biographies,
      );
      final raw = frame['p'];
      final image = raw is String && raw.isNotEmpty ? base64.decode(raw) : null;
      if ((image?.length ?? 0) > pictures) return null;
      var members = 0;
      var invitation = const <String, dynamic>{};
      if (community) {
        final count = frame['m'];
        members = count is int ? count.clamp(0, 1000000) : 0;
        final keys = frame['j'];
        if (keys is! Map || name.isEmpty) return null;
        final valid = Mesh.valid({
          ...Map<String, dynamic>.from(keys),
          'community': subject,
          'name': name,
          'about': about,
          'founder': author,
          'group': false,
        }, author);
        if (valid == null) return null;
        invitation = valid;
      }
      return Listing(
        shelf: shelf,
        subject: subject,
        author: author,
        time: stamp,
        frame: frame,
        name: name,
        about: about,
        image: image,
        members: members,
        invitation: invitation,
      );
    } catch (_) {
      return null;
    }
  }

  Future<bool> accept(Listing listing) async {
    final held = listings[listing.id];
    if (held != null && !listing.time.isAfter(held.time)) return false;
    if (held == null && listing.shelf == Shelf.community && !listing.gone) {
      if (listings.values
              .where(
                (item) =>
                    item.shelf == Shelf.community &&
                    item.author == listing.author &&
                    !item.gone,
              )
              .length >=
          share) {
        return false;
      }
    }
    listings[listing.id] = listing;
    await Ledger.list(
      listing.id,
      jsonEncode(listing.frame),
      listing.time.millisecondsSinceEpoch,
    );
    await trim();
    notifyListeners();
    return true;
  }

  Future<void> trim() async {
    final self = Courier.instance.self?.address;
    final lapsed = listings.values.where(expired).toList();
    final remaining =
        listings.values
            .where((item) => !expired(item) && item.author != self)
            .toList()
          ..sort((alpha, beta) => alpha.time.compareTo(beta.time));
    for (final item in [
      ...lapsed,
      ...remaining.take(max(0, listings.length - lapsed.length - limit)),
    ]) {
      listings.remove(item.id);
      await Ledger.unlist(item.id);
    }
  }

  Future<void> close(Listing listing) async {
    hidden.add(listing.id);
    while (hidden.length > 2000) {
      hidden.remove(hidden.first);
    }
    await Ledger.write('catalog', {'hidden': hidden.toList()});
    notifyListeners();
  }

  Future<Community?> join(Listing listing) async {
    if (listing.shelf != Shelf.community || listing.gone) return null;
    final community = await Mesh.instance.join(listing.invitation);
    if (community != null && community.icon == null && listing.image != null) {
      community.icon = listing.image;
      await Mesh.instance.update(community);
    }
    return community;
  }

  Future<void> update() async {
    final previous = renewing;
    final turn = Completer<void>();
    renewing = turn.future;
    await previous;
    try {
      final self = Courier.instance.self;
      if (self == null || Courier.instance.secret == null) return;
      final me = Courier.instance.me;
      await settle(
        Shelf.person,
        self.address,
        Courier.instance.preferences.listed
            ? (
                name: me.name,
                about: me.biography,
                picture: await thumb(me.avatar),
                members: 0,
                invitation: const <String, dynamic>{},
              )
            : null,
      );
      final wanted = <String>{};
      for (final community in Mesh.instance.communities.values.toList()) {
        if (community.founder != self.address ||
            community.group ||
            !community.listed) {
          continue;
        }
        wanted.add(community.id);
        final invitation = Mesh.instance.invitation(community);
        await settle(Shelf.community, community.id, (
          name: community.name,
          about: community.about,
          picture: await thumb(community.icon),
          members: Mesh.instance.members(community.id).length,
          invitation: {
            'key': invitation['key'],
            'keys': invitation['keys'],
            'created': invitation['created'],
          },
        ));
      }
      for (final item in listings.values.toList()) {
        if (item.shelf == Shelf.community &&
            item.author == self.address &&
            !item.gone &&
            !wanted.contains(item.subject)) {
          await settle(Shelf.community, item.subject, null);
        }
      }
    } catch (error) {
      developer.log(
        'Could not update this identity\'s listings',
        name: 'Catalog.refresh',
        level: 900,
        error: error,
      );
    } finally {
      turn.complete();
    }
  }

  Future<void> settle(Shelf shelf, String subject, Draft? draft) async {
    final held =
        listings[Listing.key(shelf, subject, Courier.instance.self!.address)];
    if (draft == null) {
      if (held != null && !held.gone) {
        await publish(await compose(shelf, subject, gone: true));
      }
      return;
    }
    final current =
        held != null &&
        !held.gone &&
        DateTime.now().difference(held.time) < renewal &&
        held.name == draft.name &&
        held.about == draft.about &&
        listEquals(held.image, draft.picture) &&
        held.invitation['key'] == draft.invitation['key'];
    if (current) return;
    await publish(
      await compose(
        shelf,
        subject,
        name: draft.name,
        about: draft.about,
        image: draft.picture,
        members: draft.members,
        invitation: draft.invitation,
      ),
    );
  }

  Future<void> publish(Map<String, dynamic> frame) async {
    final listing = check(frame);
    if (listing == null || !await accept(listing)) return;
    for (final entry in Courier.instance.channels.entries.toList()) {
      if (!entry.value.active ||
          Courier.instance.roster[entry.key]?.trusted != true) {
        continue;
      }
      deliver(entry.value, entry.key, [frame]);
    }
  }

  Future<Uint8List?> thumb(Uint8List? bytes) async {
    if (bytes == null || bytes.isEmpty) return null;
    if (bytes.length <= pictures) return bytes;
    final cache = thumbs[bytes];
    if (cache != null) return cache;
    final small = await Isolate.run(() => shrink(bytes));
    if (small != null) thumbs[bytes] = small;
    return small;
  }

  static Uint8List? shrink(Uint8List bytes) {
    final data = img.decodeImage(bytes);
    if (data == null) return null;
    for (final (width, quality) in [(160, 80), (128, 70), (96, 60)]) {
      final encoded = img.encodeJpg(
        img.copyResize(data, width: min(width, data.width)),
        quality: quality,
      );
      if (encoded.length <= pictures) return encoded;
    }
    return null;
  }

  void send(Channel channel, String peer, Map<String, dynamic> body) {
    channel.send(
      Courier.instance.seal(Signal.listing, peer, body: jsonEncode(body)),
    );
  }

  Map<String, int> clock() => {
    for (final item in listings.values)
      item.id: item.time.millisecondsSinceEpoch,
  };

  Iterable<Listing> offered() {
    final self = Courier.instance.self?.address;
    return listings.values.where(
      (item) =>
          !expired(item) &&
          !hidden.contains(item.id) &&
          (Courier.instance.preferences.spread || item.author == self),
    );
  }

  void deliver(
    Channel channel,
    String peer,
    Iterable<Map<String, dynamic>> items,
  ) {
    var pending = <Map<String, dynamic>>[];
    var size = 0;
    for (final item in items) {
      final length = jsonEncode(item).length;
      if (pending.isNotEmpty &&
          (size + length > bundle || pending.length >= batch)) {
        send(channel, peer, {'op': 'cards', 'items': pending});
        pending = [];
        size = 0;
      }
      pending.add(item);
      size += length;
    }
    if (pending.isNotEmpty) {
      send(channel, peer, {'op': 'cards', 'items': pending});
    }
  }

  void greet(String peer, Channel channel) {
    if (Courier.instance.self == null) return;
    send(channel, peer, {'op': 'have', 'clock': clock()});
  }

  void pulse() {
    ticks += 1;
    if (ticks % cadence != 0) return;
    unawaited(trim().then((_) => update()));
    final open = Courier.instance.channels.entries
        .where(
          (entry) =>
              entry.value.active &&
              Courier.instance.roster[entry.key]?.trusted == true,
        )
        .toList();
    if (open.isEmpty) return;
    final chosen = open[Random().nextInt(open.length)];
    send(chosen.value, chosen.key, {'op': 'have', 'clock': clock()});
  }

  Future<void> receive(String from, Channel channel, String body) async {
    if (Courier.instance.roster[from]?.trusted != true) return;
    final data = jsonDecode(body);
    if (data is! Map<String, dynamic>) return;

    switch (data['op']) {
      case 'have':
        final theirs = <String, int>{};
        final raw = data['clock'];
        if (raw is Map) {
          for (final entry in raw.entries.take(limit * 2)) {
            if (entry.key is String && entry.value is int) {
              theirs[entry.key as String] = entry.value as int;
            }
          }
        }
        final missing =
            offered()
                .where(
                  (item) =>
                      item.time.millisecondsSinceEpoch > (theirs[item.id] ?? 0),
                )
                .toList()
              ..sort((alpha, beta) => beta.time.compareTo(alpha.time));
        deliver(channel, from, missing.map((item) => item.frame));
        final behind = theirs.entries.any(
          (entry) =>
              !hidden.contains(entry.key) &&
              entry.value >
                  (listings[entry.key]?.time.millisecondsSinceEpoch ?? 0),
        );
        if (behind && data['reply'] != true) {
          send(channel, from, {'op': 'have', 'clock': clock(), 'reply': true});
        }
      case 'cards':
        final items = data['items'];
        if (items is! List) return;
        final fresh = <Map<String, dynamic>>[];
        for (final item in items.take(batch)) {
          if (item is! Map<String, dynamic>) continue;
          final listing = check(item);
          if (listing == null || hidden.contains(listing.id)) continue;
          if (await accept(listing)) fresh.add(item);
        }
        if (fresh.isEmpty || !Courier.instance.preferences.spread) return;
        developer.log(
          'Passing ${fresh.length} new listings on to connected trustees',
          name: 'Catalog.receive',
          level: 500,
        );
        for (final entry in Courier.instance.channels.entries.toList()) {
          if (entry.key == from ||
              !entry.value.active ||
              Courier.instance.roster[entry.key]?.trusted != true) {
            continue;
          }
          deliver(entry.value, entry.key, fresh);
        }
    }
  }
}
