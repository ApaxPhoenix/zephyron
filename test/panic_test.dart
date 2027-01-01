import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zephyron/app/auth/panic/page.dart';
import 'package:zephyron/app/theme.dart';

void main() {
  testWidgets('the panic countdown can be cancelled before it erases', (
    tester,
  ) async {
    var erased = false;
    await tester.pumpWidget(
      Builder(
        builder: (context) => MaterialApp(
          theme: Palette.compose(Brightness.light),
          routes: {
            '/': (context) => Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => Navigator.pushNamed(context, '/auth/panic'),
                  child: const Text('open'),
                ),
              ),
            ),
            '/auth/panic': (context) => const Panic(),
            '/auth': (context) {
              erased = true;
              return const SizedBox();
            },
          },
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Erasing everything'), findsOneWidget);
    expect(find.text('${Panic.grace}'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('${Panic.grace - 1}'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(Panic), findsNothing);

    await tester.pump(const Duration(seconds: Panic.grace + 2));
    expect(erased, isFalse);
  });
}
