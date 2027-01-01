import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:freerasp/freerasp.dart';
import 'package:path_provider/path_provider.dart';
import 'package:zephyron/app/layout.dart';
import 'package:zephyron/services/transport/launch.dart';
import 'package:zephyron/services/security/tripwire.dart';
import 'package:zephyron/services/native/tor.dart';

const link = MethodChannel('security');

Future<void> main() async {
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();

      Launch.channel.setMethodCallHandler((call) async {
        if (call.method == 'open' && call.arguments is String) {
          Launch.wanted.value = call.arguments as String;
        }
      });
      try {
        final first = await Launch.channel.invokeMethod<String>('initial');
        if (first != null && first.isNotEmpty) Launch.wanted.value = first;
      } catch (_) {}

      if (kReleaseMode) {
        try {
          if ((await link.invokeMethod<bool>('authorized')) != true) {
            developer.log(
              'Application signature verification check returned false or null. Terminating process.',
              name: 'main.security.signature',
              level: 1200,
              stackTrace: StackTrace.current,
            );
            exit(0);
          }
        } catch (error) {
          developer.log(
            'Failed to execute platform authorization method channel invocation',
            name: 'main.security.signature',
            level: 1200,
            error: error,
            stackTrace: StackTrace.current,
          );
          exit(0);
        }

        const digest = String.fromEnvironment('APP_CERT_HASH');
        if (digest.isEmpty) {
          developer.log(
            'APP_CERT_HASH was not provided at build time, runtime threat monitoring is disabled for this build',
            name: 'main.security.freerasp',
            level: 900,
          );
        }

        if (digest.isNotEmpty) {
          try {
            Talsec.instance.attachListener(Tripwire.callback());
            await Talsec.instance.start(
              TalsecConfig(
                androidConfig: AndroidConfig(
                  packageName: 'com.aveloux.zephyron',
                  signingCertHashes: [digest],
                  supportedStores: ['com.android.vending'],
                ),
                watcherMail: 'security@aveloux.com',
                isProd: true,
              ),
            );
          } catch (error) {
            developer.log(
              'Failed to configure or start Talsec security monitoring service',
              name: 'main.security.freerasp',
              level: 1000,
              error: error,
              stackTrace: StackTrace.current,
            );
          }
        }
      }

      try {
        unawaited(
          Sentinel.summon()
              .load('${(await getApplicationSupportDirectory()).path}/tor')
              .catchError((error) {
                developer.log(
                  'Encountered unhandled error while booting shared Tor daemon',
                  name: 'main.sentinel',
                  level: 1000,
                  error: error,
                  stackTrace: StackTrace.current,
                );
              }),
        );
      } catch (error) {
        developer.log(
          'Encountered unhandled error while resolving shared Tor daemon location',
          name: 'main.sentinel',
          level: 1000,
          error: error,
          stackTrace: StackTrace.current,
        );
      }

      SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.immersiveSticky,
        overlays: [],
      );
      runApp(const Zephyron());
    },
    (dynamic error, dynamic _) {
      developer.log(
        'Unhandled asynchronous error caught inside top-level runZonedGuarded boundary',
        name: 'main.uncaught',
        level: 1200,
        error: error,
        stackTrace: StackTrace.current,
      );
    },
  );
}
