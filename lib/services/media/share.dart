import 'package:flutter/services.dart';

class Share {
  static const MethodChannel link = MethodChannel('share');

  static Future<void> text(String text, {String? subject}) =>
      link.invokeMethod<void>('text', {'text': text, 'subject': ?subject});

  static Future<void> file(String path, {String? mime}) =>
      link.invokeMethod<void>('file', {'path': path, 'mime': ?mime});
}
