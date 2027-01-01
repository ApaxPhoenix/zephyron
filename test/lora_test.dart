import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zephyron/app/dashboard/relays/grid/node/page.dart';
import 'package:zephyron/app/dashboard/relays/grid/page.dart';
import 'package:zephyron/services/transport/lora.dart';

Future<void> settle() =>
    Future<void>.delayed(const Duration(milliseconds: 2000));

void main() {
  testWidgets('talks to the module, hears nodes and relays them', (
    tester,
  ) async {
    final sent = <String>[];
    Socket? module;
    late ServerSocket server;

    await tester.runAsync(() async {
      server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((client) {
        module = client;
        utf8.decoder.bind(client).transform(const LineSplitter()).listen((
          line,
        ) {
          sent.add(line);
          client.write(
            line == 'AT+UID?' ? '+UID=0000AAAA1111BEEF\r\n' : '+OK\r\n',
          );
        });
      });
      Lora.instance
        ..host = '127.0.0.1'
        ..port = server.port;
      await Lora.instance.start();
      await settle();

      expect(Lora.instance.online, isTrue);
      expect(Lora.instance.id, '1111BEEF');
      expect(sent.last, startsWith('AT+SEND=0,'));
      expect(sent.last, contains('Z1|hello|1111BEEF|'));

      expect(await Lora.instance.send('hello\r\nAT+RESET'), isTrue);
      expect(sent.last, endsWith('|3|hello AT+RESET'));

      sent.clear();
      const packet = 'Z1|say|2222CAFE|7|3|hi, there|friend';
      module!.write('+RCV=0,${packet.length},$packet,-42,11\r\n');
      module!.write('+RCV=0,${packet.length},$packet,-60,4\r\n');
      module!.write('+RCV=0,5,junk!,-60,4\r\n');
      await settle();

      expect(Lora.instance.stations.keys, ['2222CAFE']);
      expect(Lora.instance.stations['2222CAFE']!.rssi, -42);
      expect(Lora.instance.posts.last.text, 'hi, there|friend');
      expect(Lora.instance.posts, hasLength(2));
      expect(sent, [
        'AT+SEND=0,${packet.length},Z1|say|2222CAFE|7|2|hi, there|friend',
      ]);
    });

    await tester.pumpWidget(const MaterialApp(home: Grid()));
    expect(find.text('Node CAFE'), findsOneWidget);
    expect(find.text('hi, there|friend'), findsOneWidget);

    await tester.pumpWidget(const MaterialApp(home: Specs()));
    expect(find.text('1111BEEF'), findsOneWidget);
    expect(find.text('—'), findsWidgets);

    await tester.runAsync(() async {
      await Lora.instance.stop();
      await server.close();
    });
  });
}
