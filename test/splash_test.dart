import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zephyron/app/page.dart';
import 'package:zephyron/app/theme.dart';
import 'support.dart';

void main() {
  pictures();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(1080, 2340),
    double scale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      Builder(
        builder: (context) => MaterialApp(
          theme: Palette.compose(Brightness.light),
          home: const Splash(),
          routes: {
            '/auth': (_) => const Scaffold(body: Text('Auth page')),
            '/network': (_) => const Scaffold(body: Text('Map page')),
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('says what Zephyron stands for, a page at a time', (
    tester,
  ) async {
    await show(tester);
    for (final title in [
      'Talk freely',
      'You are the key',
      'Nobody in the middle',
      'For the people',
      'Go off the grid',
    ]) {
      expect(find.text(title), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('every page has a picture of its own', (tester) async {
    await show(tester);
    final seen = <String>{};
    for (var page = 0; page < 5; page++) {
      final image =
          tester.widget<Image>(find.byType(Image)).image as AssetImage;
      await tester.runAsync(
        () => precacheImage(
          image,
          tester.element(find.byType(Image)),
          onError: (error, _) => fail('$error'),
        ),
      );
      seen.add(image.assetName);
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
    }
    expect(seen, hasLength(5));
  });

  testWidgets('leads to an identity and to Offline Chat', (tester) async {
    await show(tester);
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(find.text('Auth page'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await show(tester);
    await tester.tap(find.text('Offline Chat'));
    await tester.pumpAndSettle();
    expect(find.text('Map page'), findsOneWidget);
  });

  testWidgets('offers to unlock when the phone has an identity', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'sessions': '["Personal"]'});
    await show(tester);
    expect(find.text('Unlock'), findsOneWidget);
    expect(find.text('Get started'), findsNothing);
  });

  testWidgets('fits a small phone with large text', (tester) async {
    await show(tester, size: const Size(960, 1704), scale: 1.3);
    for (var page = 0; page < 5; page++) {
      expect(tester.takeException(), isNull);
      await tester.fling(find.byType(PageView), const Offset(-250, 0), 1000);
      await tester.pumpAndSettle();
    }
  });
}
