import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:zephyron/models/chat/enums.dart';
import 'package:zephyron/models/person/enums.dart';
import 'package:zephyron/models/person/trustee.dart';
import 'package:zephyron/services/native/tor.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/transport/enums.dart';
import 'support.dart';

void main() {
  final courier = Courier.instance;

  setUp(() async {
    await unlock();
    reset();
    courier.roster[alice.address] = Trustee(
      address: alice.address,
      trust: Trust.trustee,
    );
  });

  Future<Wire> meet() async {
    final wire = await Wire.open();
    wire.send(sealed(alice, Signal.typing));
    final link = courier.live.last;
    await until(() => identical(courier.channels[alice.address], link));
    return wire;
  }

  test('a link that stays silent is dropped after a ping', () async {
    final wire = await meet();
    final link = courier.channels[alice.address]!;
    expect(
      await courier.ping(
        alice.address,
        limit: const Duration(milliseconds: 100),
      ),
      isNull,
    );
    expect(link.active, isFalse);
    expect(courier.channels, isNot(contains(alice.address)));
    await wire.close();
  });

  test('the link someone was last heard on is the one used', () async {
    final first = await meet();
    final old = courier.channels[alice.address];
    final second = await meet();
    expect(courier.channels[alice.address], isNot(same(old)));
    await first.close();
    await second.close();
  });

  test('a link not heard from for long is not trusted', () async {
    final wire = await meet();
    final link = courier.channels[alice.address]!;
    expect(await courier.dial(alice.address), same(link));
    link.heard = DateTime.now().subtract(Courier.horizon);
    final next = await courier
        .dial(alice.address)
        .then<Object?>((channel) => channel, onError: (Object error) => error);
    expect(next, isNot(same(link)));
    await wire.close();
  });

  test('a link the other person opens ends the wait for ours', () async {
    await introduce(bob, alice);
    final attempt = Completer<Channel>();
    courier.dialing[alice.address] = attempt;
    unawaited(courier.send(alice.address, 'Are you there?'));
    final wire = await meet();
    await until(
      () => wire.replies.any((frame) => frame['kind'] == Signal.message.name),
    );
    expect(await attempt.future, same(courier.channels[alice.address]));
    expect(courier.dialing, isEmpty);
    await wire.close();
    await until(() => courier.flushing.isEmpty);
  });

  test('a message whose link breaks waits to be sent again', () async {
    await introduce(bob, alice);
    final wire = await meet();
    unawaited(courier.send(alice.address, 'Are you there?'));
    await until(
      () => wire.replies.any((frame) => frame['kind'] == Signal.message.name),
    );
    await until(
      () => courier.threads[alice.address]!.single.status == Status.sent,
    );
    await wire.close();
    await until(
      () => courier.threads[alice.address]!.single.status == Status.sending,
    );
    await until(() => courier.flushing.isEmpty);
  });

  group('with Tor answering', () {
    late ServerSocket listener;
    late Sentinel sentinel;
    late List<String> orders;
    late bool connected;
    late bool published;

    setUp(() async {
      orders = [];
      connected = true;
      published = false;
      listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      listener.listen(
        (socket) => socket
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .listen((line) {
              orders.add(line);
              final host = bob.address.replaceAll('.onion', '');
              if (line.startsWith('ADD_ONION')) published = true;
              if (line.startsWith('DEL_ONION')) published = false;
              socket.write(switch (line) {
                'GETINFO orconn-status' =>
                  '250-orconn-status=\$AB~relay ${connected ? 'CONNECTED' : 'LAUNCHED'}\r\n250 OK\r\n',
                'GETINFO onions/detached' =>
                  '250-onions/detached=${published ? host : ''}\r\n250 OK\r\n',
                _ when line.startsWith('ADD_ONION') =>
                  '250-ServiceID=$host\r\n250 OK\r\n',
                _ => '250 OK\r\n',
              });
            }),
      );
      sentinel = Sentinel()..promise = (Completer<void>()..complete());
      Sentinel.keeper = sentinel;
      sentinel.link = await Socket.connect(
        InternetAddress.loopbackIPv4,
        listener.port,
      );
      sentinel.flow = StreamIterator(
        sentinel.link!
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter()),
      );
    });

    tearDown(() async {
      courier.renewed = null;
      courier.lost = false;
      courier.moved = false;
      sentinel.link?.destroy();
      Sentinel.keeper = null;
      await listener.close();
    });

    Future<void> publish() async {
      await sentinel.publish(
        'tor',
        bob.address.replaceAll('.onion', ''),
        'key',
      );
    }

    test('a new network makes Tor connect afresh', () async {
      await sentinel.renew(true);
      await sentinel.renew(false);
      expect(orders, [
        'SETCONF DisableNetwork=1',
        'SETCONF DisableNetwork=0 ClientUseIPv4=1 ClientUseIPv6=0',
        'SETCONF DisableNetwork=1',
        'SETCONF DisableNetwork=0 ClientUseIPv4=0 ClientUseIPv6=1',
      ]);
    });

    test('unlocking leaves a published address alone', () async {
      await publish();
      orders.clear();
      await publish();
      expect(orders, isEmpty);
    });

    test('the address is made anew once Tor is back', () async {
      await publish();
      courier.renewed = DateTime.now();
      await courier.watch();
      connected = false;
      await courier.watch();
      expect(courier.lost, isTrue);
      expect(courier.reach.value, Reach.connecting);

      orders.clear();
      await courier.watch();
      expect(orders, ['GETINFO orconn-status']);

      connected = true;
      orders.clear();
      await courier.watch();
      expect(courier.lost, isFalse);
      expect(orders.map((order) => order.split(' ').first), [
        'GETINFO',
        'GETINFO',
        'DEL_ONION',
        'ADD_ONION',
        'SIGNAL',
      ]);
    });

    test('a network that vanished makes Tor start over', () async {
      await publish();
      courier.renewed = DateTime.now();
      await courier.watch();
      courier.route = {...courier.route!, '192.0.2.7'};
      await courier.watch();
      expect(courier.moved, isTrue);
      orders.clear();
      await courier.watch();
      expect(orders.first, 'SETCONF DisableNetwork=1');
      expect(courier.lost, isTrue);
    });

    test('a second network next to the first changes nothing', () async {
      await publish();
      courier.renewed = DateTime.now();
      await courier.watch();
      courier.route = {courier.route!.first};
      orders.clear();
      await courier.watch();
      expect(courier.moved, isFalse);
      expect(orders, ['GETINFO orconn-status']);
    });

    test('a withdrawn address is not published again', () async {
      await publish();
      await sentinel.cancel(bob.address);
      orders.clear();
      await sentinel.restore();
      expect(orders, isEmpty);
    });
  });
}
