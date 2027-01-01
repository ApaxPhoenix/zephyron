import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class Launch {
  static const MethodChannel channel = MethodChannel('links');

  static final ValueNotifier<String?> wanted = ValueNotifier(null);
}
