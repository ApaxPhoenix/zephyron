import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';
import 'package:ed25519_edwards/ed25519_edwards.dart' as ed25519;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zephyron/services/transport/enums.dart';
import 'package:zephyron/models/person/identity.dart';
import 'package:zephyron/services/transport/catalog.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/transport/mesh.dart';
import 'package:zephyron/services/security/ratchet.dart';
import 'package:zephyron/services/store/database.dart' as store;
import 'package:zephyron/services/store/ledger.dart';

final alice = Identity.parse('alice test seed phrase');
final bob = Identity.parse('bob test seed phrase');
final carol = Identity.parse('carol test seed phrase');

class Paths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  final String root = Directory.systemTemp.createTempSync('zephyron_test').path;

  @override
  Future<String?> getApplicationSupportPath() async => '$root/support';

  @override
  Future<String?> getTemporaryPath() async => '$root/temporary';
}

Future<void> unlock() async {
  Courier.jitter = () => Duration.zero;
  Mesh.difficulty = 4;
  Catalog.difficulty = 4;
  Mesh.salt = Duration.zero;
  sqfliteFfiInit();
  PathProviderPlatform.instance = Paths();
  await store.Database.vault?.close();
  store.Database.vault = await databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  await Ledger.check();
}

void become(Identity identity) {
  Courier.instance.self = identity;
  Courier.instance.secret = ed25519.PrivateKey(
    Courier.decode(identity.private),
  );
}

void reset() {
  final courier = Courier.instance;
  courier.roster.clear();
  courier.threads.clear();
  courier.presence.clear();
  courier.channels.clear();
  courier.transfers.clear();
  courier.progress.clear();
  courier.waiting.clear();
  courier.focus = null;
  become(bob);
}

Map<String, dynamic> sealed(
  Identity from,
  Signal kind, {
  String? id,
  String body = '',
  Identity? to,
}) {
  final current = Courier.instance.self!;
  become(from);
  final frame = Courier.instance.seal(
    kind,
    (to ?? current).address,
    id: id,
    body: body,
  );
  become(current);
  return frame;
}

class Wire {
  final Socket client;
  final Socket server;
  final List<Map<String, dynamic>> replies = [];
  final StreamController<Map<String, dynamic>> incoming =
      StreamController.broadcast();
  bool closed = false;

  Wire(this.client, this.server) {
    client
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) {
            final frame = jsonDecode(line) as Map<String, dynamic>;
            replies.add(frame);
            incoming.add(frame);
          },
          onDone: () => closed = true,
          onError: (_) => closed = true,
        );
  }

  static Future<Wire> open() async {
    final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final client = await Socket.connect(
      InternetAddress.loopbackIPv4,
      listener.port,
    );
    final server = await listener.first;
    await listener.close();
    Courier.instance.adopt(Channel(server, incoming: true), server);
    return Wire(client, server);
  }

  void send(Map<String, dynamic> frame) {
    client.write('${jsonEncode(frame)}\n');
  }

  Future<Map<String, dynamic>> reply(String kind, String id) {
    final found = replies.where(
      (frame) => frame['kind'] == kind && frame['id'] == id,
    );
    if (found.isNotEmpty) return Future.value(found.first);
    return incoming.stream
        .firstWhere((frame) => frame['kind'] == kind && frame['id'] == id)
        .timeout(const Duration(seconds: 5));
  }

  Future<void> close() async {
    client.destroy();
    server.destroy();
  }
}

Future<void> until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('Condition was never met');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Uint8List pattern(int length) =>
    Uint8List.fromList(List.generate(length, (index) => index * 7 % 251));

Future<void> introduce(Identity from, Identity to) async {
  if (await Ratchet.paired(from, to.address)) return;
  if (Ratchet.guide(from, to.address)) {
    await Ratchet.update(to.address, await Ratchet.bundle(to));
    return;
  }
  await Ratchet.update(from.address, await Ratchet.bundle(from));
  final opening = await Ratchet.seal(to, from.address, utf8.encode('{}'));
  await Ratchet.open(from, to.address, opening);
}

Future<String> confide(Identity from, Object inner) async {
  final to = Courier.instance.self!;
  await introduce(from, to);
  final clear = utf8.encode(inner is String ? inner : jsonEncode(inner));
  return jsonEncode(await Ratchet.seal(from, to.address, clear));
}

Future<Map<String, dynamic>> piece(
  String id,
  Uint8List key,
  int sequence,
  List<int> data,
) async => {
  'v': Courier.protocol,
  'kind': 'chunk',
  'id': id,
  'seq': sequence,
  'data': base64.encode(await Ratchet.wrap(key, sequence, data)),
};

void pictures() => TestWidgetsFlutterBinding.ensureInitialized()
    .defaultBinaryMessenger
    .setMockMessageHandler('flutter/assets', (message) {
      final name = utf8.decode(
        message!.buffer.asUint8List(
          message.offsetInBytes,
          message.lengthInBytes,
        ),
      );
      if (name.startsWith('assets/images/')) {
        return SynchronousFuture(
          ByteData.sublistView(
            base64.decode(
              'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
            ),
          ),
        );
      }
      final file = File(
        '${Platform.environment['UNIT_TEST_ASSETS']}/${Uri.decodeFull(name)}',
      );
      return SynchronousFuture(
        file.existsSync() ? ByteData.sublistView(file.readAsBytesSync()) : null,
      );
    });
