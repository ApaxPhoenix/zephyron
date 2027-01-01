import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zephyron/services/security/tripwire.dart';
import 'package:zephyron/services/transport/alerts.dart';

void main() {
  late List<String> done;

  setUp(() {
    done = [];
    Tripwire.tripped = false;
    Tripwire.erase = () async => done.add('erase');
    Tripwire.lock = () async => done.add('lock');
    Tripwire.halt = () => done.add('halt');
  });

  test('instrumenting the app erases everything, then quits', () async {
    Tripwire.callback().onHooks!();
    await pumpEventQueue();
    expect(done, ['erase', 'halt']);
  });

  test('an unsafe phone locks the vault, then quits', () async {
    Tripwire.callback().onDebug!();
    await pumpEventQueue();
    expect(done, ['lock', 'halt']);
  });

  test('only the first threat is acted on', () async {
    final callback = Tripwire.callback();
    callback.onPrivilegedAccess!();
    callback.onAppIntegrity!();
    await pumpEventQueue();
    expect(done, ['lock', 'halt']);
  });

  test('it says why before it quits', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final told = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(Alerts.link, (MethodCall call) async {
          told.add((call.arguments as Map)['text'] as String);
          expect(done, ['erase']);
          return null;
        });
    Tripwire.callback().onAppIntegrity!();
    await pumpEventQueue();
    expect(told, [
      'This copy is not signed with the expected key. '
          'The account on this phone was erased.',
    ]);
    expect(done, ['erase', 'halt']);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(Alerts.link, null);
  });

  test('the app still quits when the response fails', () async {
    Tripwire.erase = () async => throw StateError('store busy');
    Tripwire.callback().onDeviceBinding!();
    await pumpEventQueue();
    expect(done, ['halt']);
  });
}
