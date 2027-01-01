import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zephyron/auth/login.dart';
import 'package:zephyron/dashboard/onboarding/index.dart';
import 'package:zephyron/services/alerts.dart';
import 'package:zephyron/services/passkey.dart';
import 'package:zephyron/theme.dart';

const seed =
    'abandon ability able about above absent absorb abstract absurd abuse '
    'access accident';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  void answer(String channel, Object? Function(MethodCall call) reply) {
    messenger.setMockMethodCallHandler(MethodChannel(channel), (call) async {
      calls.add(call);
      return reply(call);
    });
  }

  setUp(() {
    calls.clear();
    Alerts.asked = false;
    FlutterSecureStorage.setMockInitialValues({});
    answer('alerts', (call) => true);
    answer(
      'passkey',
      (call) => call.method == 'support' ? 'unsupported' : null,
    );
  });

  tearDown(() {
    for (final channel in ['alerts', 'passkey', 'explorer']) {
      messenger.setMockMethodCallHandler(MethodChannel(channel), null);
    }
  });

  Future<void> show(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Builder(
        builder: (context) => MaterialApp(
          theme: Palette.day(context),
          home: home,
          routes: {
            '/dashboard': (_) => const Scaffold(body: Text('Dashboard')),
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> past(WidgetTester tester) async {
    await tester.tap(find.text('Allow notifications'));
    await tester.pumpAndSettle();
  }

  testWidgets('notifications come first, words centred, button at the bottom', (
    tester,
  ) async {
    await show(
      tester,
      const Onboarding(name: 'Personal', passphrase: 'pass', seed: seed),
    );

    expect(find.text('Turn on notifications'), findsOneWidget);
    final height = tester.view.physicalSize.height / 3;
    final width = tester.view.physicalSize.width / 3;
    final button = find.widgetWithText(ElevatedButton, 'Allow notifications');
    expect(tester.getBottomLeft(button).dy, height - 16);
    expect(tester.getBottomLeft(button).dx, 16);
    expect(tester.getBottomRight(button).dx, width - 16);
    expect(
      tester.getCenter(find.text('Turn on notifications')).dy,
      lessThan(height / 2),
    );

    await past(tester);
    expect(calls.map((call) => call.method), contains('permit'));
    expect(Alerts.asked, isTrue);
    expect(find.text('Turn on notifications'), findsNothing);
  });

  testWidgets('a phone without a passkey still hands over the words', (
    tester,
  ) async {
    await show(
      tester,
      const Onboarding(name: 'Personal', passphrase: 'pass', seed: seed),
    );
    await past(tester);

    expect(find.text('Save your recovery words'), findsOneWidget);
    expect(find.text('Download recovery words'), findsOneWidget);
    expect(find.text('Set up passkey'), findsNothing);
    expect(find.text('Skip'), findsNothing);

    // Leaving without the words asks first.
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Save your recovery words?'), findsOneWidget);
    await tester.tap(find.text('Continue without'));
    await tester.pumpAndSettle();
    expect(find.text('Dashboard'), findsOneWidget);
  });

  testWidgets('the recovery words download as a numbered list', (tester) async {
    List<int>? written;
    answer('explorer', (call) {
      written = (call.arguments as Map)['bytes'] as List<int>;
      return true;
    });
    await show(
      tester,
      const Onboarding(name: 'Personal', passphrase: 'pass', seed: seed),
    );
    await past(tester);

    await tester.tap(find.text('Download recovery words'));
    await tester.pumpAndSettle();
    final text = utf8.decode(written!);
    expect(text, contains('1. abandon'));
    expect(text, contains('12. accident'));
    expect(find.text('Recovery words saved'), findsOneWidget);

    // Saved, so nothing stands between the person and the dashboard.
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Dashboard'), findsOneWidget);
  });

  testWidgets('a passkey seals the passphrase to the phone', (tester) async {
    answer('passkey', (call) {
      if (call.method == 'support') return 'ready';
      if (call.method == 'seal') return Uint8List.fromList([1, 2, 3]);
      return null;
    });
    answer('explorer', (call) => true);
    await show(
      tester,
      const Onboarding(name: 'Personal', passphrase: 'pass', seed: seed),
    );
    await past(tester);

    expect(find.text('Unlock faster with a passkey'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);

    await tester.tap(find.text('Download recovery words'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Set up passkey'));
    await tester.pumpAndSettle();

    final seal = calls.firstWhere((call) => call.method == 'seal');
    expect((seal.arguments as Map)['secret'], 'pass');
    expect(await Passkey.enrolled('Personal'), isTrue);
    expect(find.text('Dashboard'), findsOneWidget);
  });

  testWidgets('a turned down passkey prompt stays put', (tester) async {
    answer('passkey', (call) => call.method == 'support' ? 'ready' : null);
    await show(
      tester,
      const Onboarding(name: 'Personal', passphrase: 'pass', seed: seed),
    );
    await past(tester);

    await tester.tap(find.text('Set up passkey'));
    await tester.pumpAndSettle();
    expect(await Passkey.enrolled('Personal'), isFalse);
    expect(find.text('Unlock faster with a passkey'), findsOneWidget);
  });

  testWidgets('the unlock screen offers a passkey only where there is one', (
    tester,
  ) async {
    answer('passkey', (call) => call.method == 'support' ? 'ready' : null);
    FlutterSecureStorage.setMockInitialValues({
      'sessions': '["Personal"]',
      Passkey.slot('Personal'): base64.encode([1, 2, 3]),
    });
    await show(tester, const Login());
    expect(find.text('Unlock with passkey'), findsOneWidget);

    FlutterSecureStorage.setMockInitialValues({'sessions': '["Personal"]'});
    await show(tester, const Login(key: ValueKey('again')));
    expect(find.text('Unlock with passkey'), findsNothing);
  });

  testWidgets('a turned down passkey prompt leaves the identity locked', (
    tester,
  ) async {
    answer('passkey', (call) => call.method == 'support' ? 'ready' : null);
    FlutterSecureStorage.setMockInitialValues({
      'sessions': '["Personal"]',
      Passkey.slot('Personal'): base64.encode([1, 2, 3]),
    });
    await show(tester, const Login());

    await tester.tap(find.text('Unlock with passkey'));
    await tester.pumpAndSettle();
    expect(calls.map((call) => call.method), contains('unseal'));
    expect(find.text('Welcome back'), findsOneWidget);
    expect(await Passkey.enrolled('Personal'), isTrue);
  });
}
