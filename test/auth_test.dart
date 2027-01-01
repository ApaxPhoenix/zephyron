import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zephyron/app/auth/page.dart';
import 'package:zephyron/app/auth/signup.dart';
import 'package:zephyron/app/theme.dart';
import 'support.dart';

void main() {
  pictures();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  Future<void> show(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Builder(
        builder: (context) => MaterialApp(
          theme: Palette.compose(Brightness.light),
          home: const Auth(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('registration is the first screen and starts locked', (
    tester,
  ) async {
    await show(tester);

    expect(find.text('Create your identity'), findsOneWidget);
    expect(find.text('Welcome back'), findsNothing);
    expect(find.text('Name this identity'), findsOneWidget);
    expect(find.text('Your recovery phrase'), findsNothing);
    expect(
      find.image(const AssetImage('assets/images/identity.png')),
      findsOneWidget,
    );
    expect(find.byType(Image), findsOneWidget);

    final create = find.widgetWithText(ElevatedButton, 'Create identity');
    await tester.scrollUntilVisible(
      create,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.widget<ElevatedButton>(create).onPressed, isNull);

    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(tester.widget<ElevatedButton>(create).onPressed, isNotNull);
  });

  testWidgets('registration explains what is wrong with a passphrase', (
    tester,
  ) async {
    await show(tester);

    await tester.enterText(find.byType(TextFormField).at(1), 'short');
    await tester.pumpAndSettle();
    expect(find.text('Use at least 12 characters'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(1), 'longenoughpass');
    await tester.pumpAndSettle();
    expect(find.text('Add an uppercase letter'), findsOneWidget);
  });

  testWidgets('registration ticks off what a passphrase has', (tester) async {
    await show(tester);
    List<String> met() => tester
        .widgetList<Rule>(find.byType(Rule))
        .where((rule) => rule.known)
        .map((rule) => rule.label)
        .toList();
    expect(find.byType(Rule), findsNWidgets(5));
    expect(met(), isEmpty);

    await tester.enterText(find.byType(TextFormField).at(1), 'short1');
    await tester.pumpAndSettle();
    expect(met(), ['Lowercase', 'Number']);

    await tester.enterText(find.byType(TextFormField).at(1), 'Long enough 1!');
    await tester.pumpAndSettle();
    expect(met(), hasLength(5));
  });

  testWidgets('the unlock screen is one tap away', (tester) async {
    await show(tester);

    final link = find.text('Already have an identity? Unlock it');
    await tester.scrollUntilVisible(
      link,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(link);
    await tester.pumpAndSettle();

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Unlock'), findsOneWidget);
    expect(find.text('Create your first identity'), findsOneWidget);

    await tester.tap(find.text('Create your first identity'));
    await tester.pumpAndSettle();
    expect(find.text('Create your identity'), findsOneWidget);
  });

  testWidgets('a phone with an identity opens on the unlock page', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'sessions': '["Personal"]'});
    await show(tester);

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Create your identity'), findsNothing);
  });
}
