import 'dart:developer' as developer;
import 'dart:io';
import 'package:freerasp/freerasp.dart';
import 'package:zephyron/services/transport/alerts.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/store/session.dart';
import 'package:zephyron/services/security/enums.dart';

class Tripwire {
  static Future<void> Function() erase = () async {
    await Courier.instance.stop();
    await Session.purge();
  };
  static Future<void> Function() lock = () async {
    await Courier.instance.stop();
    await Session.dispose();
  };
  static void Function() halt = () => exit(0);

  static bool tripped = false;

  static ThreatCallback callback() {
    Future<void> on(String level, Response reply) async {
      if (tripped) return;
      tripped = true;
      developer.log(
        'Runtime protection detected: $level. Responding with ${reply.name}.',
        name: 'Tripwire.trip',
        level: 1200,
      );
      try {
        await (reply == Response.purge ? erase() : lock());
      } catch (error) {
        developer.log(
          'Failed to finish the threat response before exiting',
          name: 'Tripwire.trip',
          level: 1200,
          error: error,
        );
      } finally {
        await Alerts.show(
          3,
          'Zephyron closed itself',
          reply == Response.purge
              ? '$level. The account on this phone was erased.'
              : '$level. Your account is locked, not erased.',
        ).timeout(const Duration(seconds: 1), onTimeout: () {});
        halt();
      }
    }

    return ThreatCallback(
      onHooks: () => on('Hooking framework active', Response.purge),
      onAppIntegrity: () =>
          on('This copy is not signed with the expected key', Response.purge),
      onDeviceBinding: () =>
          on('App data moved to another device', Response.purge),
      onDebug: () => on('Debugger attached', Response.lock),
      onPrivilegedAccess: () => on('Root or jailbreak detected', Response.lock),
      onSimulator: () => on('Emulator detected', Response.lock),
      onTimeSpoofing: () => on('Device clock spoofed', Response.lock),
      onAutomation: () => on('Automation tooling detected', Response.lock),
      onMalware: (_) => on('Malware detected', Response.lock),
    );
  }
}
