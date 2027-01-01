import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/widgets/form/consent.dart';
import 'support.dart';

void main() {
  pictures();
  late bool allowed;
  late bool answer;
  late int asked;
  bool? outcome;

  Consent page({Future<bool> Function()? check}) => Consent(
    image: 'microphone',
    title: 'Let them hear you',
    text: 'Why it is needed.',
    action: 'Allow microphone',
    refused: 'The microphone is off.',
    check: check ?? () async => allowed,
    ask: () async {
      asked++;
      return allowed = answer;
    },
  );

  Future<void> open(WidgetTester tester, Consent consent) async {
    outcome = null;
    await tester.pumpWidget(
      Builder(
        builder: (context) => MaterialApp(
          theme: Palette.compose(Brightness.light),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => outcome = await consent.fetch(context),
              child: const Text('Record'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Record'));
    await tester.pumpAndSettle();
  }

  setUp(() {
    allowed = false;
    answer = true;
    asked = 0;
  });

  testWidgets('stays away when it is allowed already', (tester) async {
    allowed = true;
    await open(tester, page());
    expect(outcome, isTrue);
    expect(find.byType(Consent), findsNothing);
    expect(asked, 0);
  });

  testWidgets('says why before the phone asks', (tester) async {
    await open(tester, page());
    expect(find.text('Why it is needed.'), findsOneWidget);
    expect(asked, 0);
    await tester.tap(find.text('Allow microphone'));
    await tester.pumpAndSettle();
    expect(asked, 1);
    expect(outcome, isTrue);
    expect(find.byType(Consent), findsNothing);
  });

  testWidgets('not now leaves without asking', (tester) async {
    await open(tester, page());
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(asked, 0);
    expect(outcome, isFalse);
  });

  testWidgets('a refusal leads to the settings, and back when it is on', (
    tester,
  ) async {
    answer = false;
    await open(tester, page());
    await tester.tap(find.text('Allow microphone'));
    await tester.pumpAndSettle();
    expect(find.textContaining('The microphone is off.'), findsOneWidget);
    expect(find.text('Open settings'), findsOneWidget);
    expect(outcome, isNull);

    allowed = true;
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(outcome, isTrue);
  });

  testWidgets('a phone that cannot tell is not held up', (tester) async {
    await open(tester, page(check: () async => throw StateError('none')));
    expect(outcome, isTrue);
    expect(find.byType(Consent), findsNothing);
  });

  testWidgets('each permission has a page of its own', (tester) async {
    final all = [Consent.microphone, Consent.camera, Consent.location];
    expect({for (final one in all) one.image}, hasLength(3));
    for (final one in all) {
      await tester.pumpWidget(
        Builder(
          builder: (context) => MaterialApp(
            theme: Palette.compose(Brightness.light),
            home: KeyedSubtree(key: ValueKey(one.image), child: one),
          ),
        ),
      );
      expect(
        find.image(AssetImage('assets/images/${one.image}.png')),
        findsOneWidget,
      );
      expect(find.text(one.title), findsOneWidget);
      expect(find.text(one.action), findsOneWidget);
      await tester.runAsync(
        () => precacheImage(
          tester.widget<Image>(find.byType(Image)).image,
          tester.element(find.byType(Image)),
          onError: (error, _) => fail('$error'),
        ),
      );
    }
  });
}
