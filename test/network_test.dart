import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;
import 'package:zephyron/app/network/page.dart';
import 'package:zephyron/app/network/settings/page.dart';
import 'package:zephyron/app/network/state.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/models/place/enums.dart';
import 'package:zephyron/models/place/map.dart';
import 'package:zephyron/widgets/form/consent.dart';
import 'support.dart';

void main() {
  pictures();
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const places = MethodChannel('flutter.baseflow.com/geolocator');
  late Directory folder;
  late int permission;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('network');
    permission = 0;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(paths, (_) async => folder.path);
    messenger.setMockMethodCallHandler(places, (call) async {
      return switch (call.method) {
        'isLocationServiceEnabled' => true,
        'checkPermission' => permission,
        'requestPermission' => permission = 2,
        'getCurrentPosition' => {
          'latitude': 48.8566,
          'longitude': 2.3522,
          'timestamp': 0,
        },
        _ => null,
      };
    });
  });

  tearDown(() => folder.deleteSync(recursive: true));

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
          home: const Network(),
          routes: {
            '/network/settings': (_) => const Settings(),
            '/network/middleware': (_) =>
                const Scaffold(body: Text('Download page')),
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('asks for the location on its own page, once', (tester) async {
    await show(tester);
    expect(find.text(Consent.location.title), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.byType(Consent), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await show(tester);
    expect(find.byType(Consent), findsNothing);
  });

  testWidgets('is an empty map with everything around it', (tester) async {
    await show(tester);
    expect(find.byType(MapLibreMap), findsNothing);
    expect(find.text('Offline Chat'), findsOneWidget);
    expect(find.text('Search here'), findsOneWidget);
    expect(find.byTooltip('Where am I'), findsOneWidget);
    expect(find.byTooltip('Directions'), findsOneWidget);
    expect(find.byTooltip('Zoom in'), findsOneWidget);
    expect(find.byType(Dot), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows where you are after being allowed to', (tester) async {
    await show(tester);
    await tester.tap(find.byTooltip('Where am I'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Allow location'));
    await tester.pumpAndSettle();
    expect(find.byType(Consent), findsNothing);
    expect(find.byType(Dot), findsOneWidget);
  });

  testWidgets('leads to the download and to the settings', (tester) async {
    await show(tester);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Download map'));
    await tester.pumpAndSettle();
    expect(find.text('Download page'), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Map settings'));
    await tester.pumpAndSettle();
    expect(find.text('Rendering speed'), findsOneWidget);
    await tester.tap(find.text('Appearance mode'));
    await tester.pumpAndSettle();
    expect(find.text('Same as phone'), findsNWidgets(2));
    expect(find.text('Grayscale'), findsNothing);
  });

  testWidgets('finds streets with marks in their names', (tester) async {
    permission = 2;
    final file = File('${folder.path}/misc/locations.db')
      ..createSync(recursive: true);
    final streets = sqlite3.open(file.path)
      ..execute('''
        CREATE TABLE locations(id INTEGER PRIMARY KEY, ascii TEXT, iso TEXT, code TEXT, latitude REAL, longitude REAL);
        CREATE VIRTUAL TABLE search USING fts5(ascii, content='', detail=column, columnsize=0, tokenize='unicode61 remove_diacritics 2');
      ''');
    for (final (index, name) in const [
      'Saint-Denis, France',
      "Rue de l'Église, Saint-Denis",
      'Rue de Rivoli, Paris',
    ].indexed) {
      streets
        ..execute("INSERT INTO locations VALUES(?, ?, 'FR', 'ST', 48.9, 2.3)", [
          index,
          name,
        ])
        ..execute('INSERT INTO search(rowid, ascii) VALUES(?, ?)', [
          index,
          name,
        ]);
    }
    streets.close();
    await show(tester);

    for (final (query, hits) in const [
      ("rue de l'eglise", ["Rue de l'Église, Saint-Denis"]),
      ('saint-denis', ['Saint-Denis, France', "Rue de l'Église, Saint-Denis"]),
      ('rivoli "paris', ['Rue de Rivoli, Paris']),
      ('NOT', <String>[]),
      ("'-", <String>[]),
    ]) {
      await tester.enterText(find.byType(TextFormField), query);
      await tester.pump(const Duration(milliseconds: 300));
      for (var round = 0; round < 10; round++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(
        tester
            .widgetList<ListTile>(
              find.descendant(
                of: find.byType(Overlay),
                matching: find.byWidgetPredicate(
                  (item) => item is ListTile && item.dense == true,
                ),
              ),
            )
            .map((item) => (item.title! as Text).data),
        hits,
        reason: query,
      );
    }
  });

  testWidgets('follows the phone and turns back to north', (tester) async {
    permission = 2;
    for (final (name, file) in [
      ('light', 'styles/light.json'),
      ('dark', 'styles/dark.json'),
      ('tiles', 'tiles/protomaps.pmtiles'),
    ]) {
      File('${folder.path}/$file')
        ..createSync(recursive: true)
        ..writeAsStringSync('{"name":"$name","water":"#31353f"}');
    }
    final messenger = tester.binding.defaultBinaryMessenger;
    final charts = [
      SystemChannels.platform_views,
      for (var index = 0; index < 10; index++)
        MethodChannel('plugins.flutter.io/maplibre_gl_$index'),
    ];
    for (final channel in charts) {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'create' ? 1 : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    addTearDown(() => notifier.value = const Map());

    Future<MapLibreMap> settle(String name) async {
      for (var round = 0; round < 100; round++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        for (final chart in tester.widgetList<MapLibreMap>(
          find.byType(MapLibreMap),
        )) {
          if (chart.styleString.contains('"name":"$name"')) return chart;
        }
      }
      fail('The $name map never came');
    }

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await show(tester);
    await settle('dark');
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await settle('light');
    notifier.value = notifier.value.copyWith(appearance: Appearance.dark);
    final chart = await settle('dark');
    expect(chart.styleString, contains('"water":"#0C2C66"'));

    expect(chart.compassEnabled, isFalse);
    expect(find.byTooltip('Face north'), findsNothing);
    chart.onCameraMove!(
      const CameraPosition(target: LatLng(48.8, 2.3), zoom: 9, bearing: 50),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      tester.getCenter(find.byTooltip('Face north')).dy,
      closeTo(tester.getCenter(find.byTooltip('Directions')).dy, 1),
    );
    expect(tester.takeException(), isNull);
    notifier.value = notifier.value.copyWith(appearance: Appearance.light);
    expect((await settle('light')).initialCameraPosition?.bearing, 50);
    chart.onCameraMove!(const CameraPosition(target: LatLng(48.8, 2.3)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byTooltip('Face north'), findsNothing);
  });

  testWidgets('says why a search finds nothing', (tester) async {
    await show(tester);
    await tester.enterText(find.byType(TextFormField), 'Paris');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() => Future<void>.delayed(Durations.short4));
    await tester.pumpAndSettle();
    expect(find.text('Download the map to search its places'), findsOneWidget);
  });

  testWidgets('fits a small phone with large text', (tester) async {
    await show(tester, size: const Size(960, 1704), scale: 1.3);
    expect(tester.takeException(), isNull);
    await tester.drag(find.text('Offline Chat'), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
