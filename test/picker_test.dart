import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/widgets/form/picker.dart';

void main() {
  Future<List<String>> show(
    WidgetTester tester, {
    String? value,
    String? hint,
    bool enabled = true,
    TargetPlatform platform = TargetPlatform.android,
  }) async {
    final chosen = <String>[];
    var current = value;
    await tester.pumpWidget(
      MaterialApp(
        theme: Palette.compose(Brightness.dark).copyWith(platform: platform),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: StatefulBuilder(
              builder: (context, refresh) => Picker<String>(
                value: current,
                hint: hint,
                options: const [('system', 'System'), ('dark', 'Dark')],
                pick: enabled
                    ? (option) => refresh(() {
                        chosen.add(option);
                        current = option;
                      })
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
    return chosen;
  }

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('picking an option updates it on ${platform.name}', (
      tester,
    ) async {
      final chosen = await show(tester, value: 'system', platform: platform);
      expect(find.text('Dark'), findsNothing);
      await tester.tap(find.text('System'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      expect(chosen, ['dark']);
      expect(find.text('Dark'), findsOneWidget);
      expect(find.text('System'), findsNothing);
    });
  }

  testWidgets('the menu is as wide as its field', (tester) async {
    await show(tester, hint: 'Choose');
    final field = tester.getSize(find.byType(Picker<String>)).width;
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(PopupMenuItem<String>).first).width,
      field,
    );
  });

  testWidgets('a locked field does not open', (tester) async {
    await show(tester, hint: 'Choose', enabled: false);
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    expect(find.text('Dark'), findsNothing);
  });
}
