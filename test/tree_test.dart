import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zephyron/app/tree.dart';

void main() {
  test('every page folder is an address and every address a folder', () {
    final folders = [
      for (final file in Directory('lib/app').listSync(recursive: true))
        if (file.path.replaceAll(r'\', '/') case final path
            when path.endsWith('/page.dart'))
          path == 'lib/app/page.dart'
              ? '/'
              : path.substring(
                  'lib/app'.length,
                  path.length - '/page.dart'.length,
                ),
    ];
    expect(Tree.pages.keys, unorderedEquals(folders));
    expect(Tree.pages.keys, containsAll(Tree.sheets));
  });

  test('folder names are plain words', () {
    for (final file in Directory('lib').listSync(recursive: true)) {
      expect(
        file.path.replaceAll(r'\', '/'),
        matches(RegExp(r'^lib(/[a-z]+)+(\.dart)?$')),
      );
    }
  });

  test('sheets rise and everything else slides in', () {
    for (final name in Tree.pages.keys) {
      final route = Tree.compose(RouteSettings(name: name))!;
      expect(route.settings.name, name);
      expect(
        route,
        Tree.sheets.contains(name)
            ? isA<CupertinoSheetRoute<void>>()
            : isA<MaterialPageRoute<void>>(),
      );
    }
  });

  test('an unknown address opens nothing', () {
    expect(Tree.compose(const RouteSettings(name: '/nowhere')), isNull);
    expect(Tree.compose(const RouteSettings()), isNull);
  });
}
