import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zephyron/app/dashboard/settings/page.dart';
import 'package:zephyron/services/transport/enums.dart';
import 'package:zephyron/models/person/profile.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/security/passkey.dart';
import 'package:zephyron/services/store/session.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/widgets/frame/sheet.dart';
import 'support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  setUpAll(unlock);

  setUp(() {
    reset();
    calls.clear();
    Courier.instance.reach.value = Reach.online;
    Courier.instance.me = Profile(name: 'Bob Stone');
    Session.profile = 'Personal';
    messenger.setMockMethodCallHandler(Passkey.link, (call) async {
      calls.add(call);
      return call.method == 'support' ? 'ready' : null;
    });
  });

  tearDown(() {
    Session.profile = null;
    messenger.setMockMethodCallHandler(Passkey.link, null);
  });

  Future<void> show(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Builder(
        builder: (context) =>
            MaterialApp(theme: Palette.compose(Brightness.light), home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<Finder> reach(WidgetTester tester) async {
    final tile = find.widgetWithText(SwitchListTile, 'Unlock with Passkey');
    await tester.scrollUntilVisible(
      tile,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    return tile;
  }

  testWidgets('the passphrase sheet only lets the right passphrase through', (
    tester,
  ) async {
    String? answer = 'unset';
    await show(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => answer = await Sheets.passphrase(
              context,
              title: 'Set Up Passkey',
              message: 'Enter it once.',
              check: (input) async => input == 'Right passphrase 1!',
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Set Up Passkey'), findsOneWidget);

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your passphrase'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'wrong');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(
      find.text('That is not this identity\'s passphrase'),
      findsOneWidget,
    );
    expect(answer, 'unset');

    await tester.enterText(find.byType(TextField), 'Right passphrase 1!');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Set Up Passkey'), findsNothing);
    expect(answer, 'Right passphrase 1!');
  });

  testWidgets('backing out of the passphrase sheet answers nothing', (
    tester,
  ) async {
    String? answer = 'unset';
    await show(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => answer = await Sheets.passphrase(
              context,
              title: 'Set Up Passkey',
              message: 'Enter it once.',
              check: (input) async => true,
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(answer, isNull);
  });

  testWidgets('settings show the passkey is off and can turn it on', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    await show(tester, const Vault());

    final tile = await reach(tester);
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    expect(tester.widget<SwitchListTile>(tile).onChanged, isNotNull);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('Set Up Passkey'), findsOneWidget);
  });

  testWidgets('settings turn a passkey off', (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      Passkey.slot('Personal'): base64.encode([1, 2, 3]),
    });
    await show(tester, const Vault());

    final tile = await reach(tester);
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(calls.map((call) => call.method), contains('forget'));
    expect(await Passkey.enrolled('Personal'), isFalse);
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    expect(
      find.text('Passkey removed. Unlock with your passphrase.'),
      findsOneWidget,
    );
  });

  testWidgets('without a screen lock the switch waits', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    messenger.setMockMethodCallHandler(
      Passkey.link,
      (call) async => call.method == 'support' ? 'unset' : null,
    );
    await show(tester, const Vault());

    final tile = await reach(tester);
    expect(tester.widget<SwitchListTile>(tile).onChanged, isNull);
    expect(
      find.text('Turn on a screen lock in your phone\'s settings first'),
      findsOneWidget,
    );
  });

  testWidgets('a phone that cannot hold a passkey shows no switch', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    messenger.setMockMethodCallHandler(
      Passkey.link,
      (call) async => call.method == 'support' ? 'unsupported' : null,
    );
    await show(tester, const Vault());
    await tester.scrollUntilVisible(
      find.text('Panic Wipe'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Unlock with Passkey'), findsNothing);
  });
}
