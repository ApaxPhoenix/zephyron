import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' show sha512;
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

final DynamicLibrary library = () {
  if (!Platform.isAndroid) throw UnsupportedError('Android');
  try {
    return DynamicLibrary.open('libtor.so');
  } catch (error) {
    developer.log(
      'Failed to load libtor dynamic library',
      name: 'library',
      level: 1000,
      error: error,
      stackTrace: StackTrace.current,
    );
    rethrow;
  }
}();

final DynamicLibrary system = () {
  try {
    return DynamicLibrary.open('libc.so');
  } catch (error) {
    developer.log(
      'Failed to load libc dynamic library',
      name: 'system',
      level: 1000,
      error: error,
      stackTrace: StackTrace.current,
    );
    rethrow;
  }
}();

final Pointer<Utf8> Function() release = library
    .lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>(
      'tor_api_get_provider_version',
    );

final Pointer<Void> Function() allocate = library
    .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
      'tor_main_configuration_new',
    );

final int Function(Pointer<Void>, int, Pointer<Pointer<Utf8>>) configure =
    library.lookupFunction<
      Int32 Function(Pointer<Void>, Int32, Pointer<Pointer<Utf8>>),
      int Function(Pointer<Void>, int, Pointer<Pointer<Utf8>>)
    >('tor_main_configuration_set_command_line');

final int Function(Pointer<Void>) socket = library
    .lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>(
      'tor_main_configuration_setup_control_socket',
    );

final void Function(Pointer<Void>) free = library
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'tor_main_configuration_free',
    );

final int Function(Pointer<Void>) launch = library
    .lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>(
      'tor_run_main',
    );

final int Function(int, int, int, int, int) limited = system
    .lookupFunction<
      Int32 Function(Int32, Uint64, Uint64, Uint64, Uint64),
      int Function(int, int, int, int, int)
    >('prctl');

final int Function(Pointer<Utf8>, int) permit = system
    .lookupFunction<
      Int32 Function(Pointer<Utf8>, Uint32),
      int Function(Pointer<Utf8>, int)
    >('chmod');

void grant(String path, int mode) {
  final pointer = path.toNativeUtf8();
  try {
    permit(pointer, mode);
  } catch (error) {
    developer.log(
      'Failed to execute system permission modification',
      name: 'grant',
      level: 1000,
      error: error,
      stackTrace: StackTrace.current,
    );
  } finally {
    calloc.free(pointer);
  }
}

class Tor {
  String? path;
  String? library;
  String? bridge;
  String host;
  int port;
  List<String> flags;

  static const int tunnel = 9080;

  Pointer<Void> state = nullptr;
  Isolate? isolate;

  Tor({
    this.path,
    this.library,
    this.bridge,
    this.host = '127.0.0.1',
    this.port = 9050,
    this.flags = const [],
  });

  static String get version {
    try {
      final link = release();
      if (link != nullptr) return link.toDartString();
    } catch (error) {
      developer.log(
        'Failed to query native Tor provider version string',
        name: 'Tor.version',
        level: 500,
        error: error,
        stackTrace: StackTrace.current,
      );
    }
    return 'Unknown';
  }

  static Future<Tunnel> connect(
    String target, [
    int port = 80,
    Duration limit = const Duration(seconds: 120),
  ]) async {
    Socket? socket;
    try {
      socket = await Socket.connect(
        '127.0.0.1',
        9050,
        timeout: const Duration(seconds: 10),
      );

      final inbox = StreamController<Uint8List>();
      final buffer = BytesBuilder(copy: false);
      final greeting = Completer<void>();
      final opened = Completer<void>();
      var stage = 0;

      void fail(Object error) {
        if (!greeting.isCompleted) greeting.completeError(error);
        if (!opened.isCompleted) opened.completeError(error);
      }

      final subscription = socket.listen(
        (chunk) {
          if (stage == 2) {
            inbox.add(chunk);
            return;
          }
          buffer.add(chunk);
          var bytes = buffer.takeBytes();

          if (stage == 0) {
            if (bytes.length < 2) {
              buffer.add(bytes);
              return;
            }
            if (bytes[1] != 0x00) {
              fail(StateError('Proxy authentication rejected'));
              return;
            }
            stage = 1;
            greeting.complete();
            bytes = bytes.sublist(2);
          }

          if (stage == 1) {
            if (bytes.length < 5) {
              buffer.add(bytes);
              return;
            }
            if (bytes[1] != 0x00) {
              final reason = switch (bytes[1]) {
                0x01 => 'general failure',
                0x02 => 'not allowed',
                0x03 => 'network unreachable',
                0x04 => 'host unreachable',
                0x05 => 'connection refused',
                0x06 => 'circuit timed out',
                0x07 => 'command not supported',
                0x08 => 'address type not supported',
                0xF0 => 'onion service descriptor not found',
                0xF1 => 'onion service descriptor is invalid',
                0xF2 => 'onion service introduction failed',
                0xF3 => 'onion service rendezvous failed',
                0xF4 => 'onion service needs client authorization',
                0xF5 => 'onion service client authorization was wrong',
                0xF6 => 'onion address is invalid',
                0xF7 => 'onion service introduction timed out',
                _ => 'code ${bytes[1]}',
              };
              fail(StateError('Proxy connection failed: $reason'));
              return;
            }
            final size = switch (bytes[3]) {
              0x04 => 22,
              0x03 => 7 + bytes[4],
              _ => 10,
            };
            if (bytes.length < size) {
              buffer.add(bytes);
              return;
            }
            stage = 2;
            opened.complete();
            if (bytes.length > size) inbox.add(bytes.sublist(size));
          }
        },
        onError: (Object error) {
          fail(error);
          if (stage == 2) inbox.addError(error);
        },
        onDone: () {
          fail(const SocketException('Proxy closed the connection'));
          inbox.close();
        },
        cancelOnError: false,
      );
      inbox.onCancel = subscription.cancel;

      socket.add([0x05, 0x01, 0x00]);
      await greeting.future.timeout(const Duration(seconds: 10));

      final bytes = utf8.encode(target);

      socket.add(<int>[
        0x05,
        0x01,
        0x00,
        0x03,
        bytes.length,
        ...bytes,
        (port >> 8) & 0xFF,
        port & 0xFF,
      ]);

      await opened.future.timeout(limit);
      return Tunnel(socket, inbox.stream);
    } catch (error) {
      socket?.destroy();
      developer.log(
        'Failed to connect to peer through SOCKS5 proxy',
        name: 'Tor.connect',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
      rethrow;
    }
  }

  Future<void> start() async {
    developer.log(
      'Starting Tor runtime initialization workflow',
      name: 'Tor.boot',
      level: 800,
    );

    path ??= '${(await getApplicationSupportDirectory()).path}/tor';

    final folder = Directory(path!);
    if (!folder.existsSync()) {
      folder.createSync(recursive: true);
      developer.log(
        'Created isolated data directory for process execution',
        name: 'Tor.boot',
        level: 800,
      );
    }

    if (Platform.isAndroid || Platform.isLinux || Platform.isMacOS) {
      grant(path!, 448);
    }

    String? plugin;
    if (Platform.isIOS) {
      try {
        final opened = await const MethodChannel(
          'tor',
        ).invokeMethod<int>('transport', '$path/transport');
        if (opened != null && opened > 0) {
          plugin = 'obfs4 socks5 127.0.0.1:$opened';
        }
      } catch (error) {
        developer.log(
          'Failed to start the obfs4 transport inside the app',
          name: 'Tor.boot',
          level: 900,
          error: error,
          stackTrace: StackTrace.current,
        );
      }
    } else {
      if (library == null) {
        try {
          final bundle = await const MethodChannel(
            'security',
          ).invokeMethod<String>('packages');

          if (bundle != null && bundle.isNotEmpty) {
            final source = File('$bundle/libobfs4proxy.so');
            final target = File('$path/libobfs4proxy.so');

            if (source.existsSync()) {
              if (!target.existsSync() ||
                  target.lengthSync() != source.lengthSync()) {
                await source.copy(target.path);
                developer.log(
                  'Copied transport proxy binary to local working directory',
                  name: 'Tor.boot',
                  level: 800,
                );
              }
              library = target.path;
            }
          }
        } catch (error) {
          developer.log(
            'Failed to locate transport proxy binary from platform environment',
            name: 'Tor.boot',
            level: 500,
            error: error,
            stackTrace: StackTrace.current,
          );
        }
      }
      if (library != null &&
          library!.isNotEmpty &&
          File(library!).existsSync()) {
        if (Platform.isAndroid || Platform.isLinux || Platform.isMacOS) {
          grant(library!, 448);
        }
        plugin = 'obfs4 exec $library';
      }
    }

    final orders = <String>[
      '--DataDirectory',
      path!,
      '--SocksPort',
      '$host:$port ExtendedErrors',
      '--HTTPTunnelPort',
      '$host:$tunnel',
      if (Platform.isIOS) ...[
        '--ControlPort',
        'auto',
        '--ControlPortWriteToFile',
        '$path/control',
      ] else ...[
        '--ControlPort',
        'unix:$path/control.sock',
        '--ControlSocketsGroupWritable',
        '0',
      ],
      '--CookieAuthentication',
      '1',
      '--CookieAuthFile',
      '$path/cookie',
      '--AvoidDiskWrites',
      '1',
      '--SafeLogging',
      '1',
      '--HardwareAccel',
      '1',
      '--NumPrimaryGuards',
      '60',
      '--LearnCircuitBuildTimeout',
      '0',
      '--CircuitBuildTimeout',
      '30',
      '--HiddenServiceStatistics',
      '0',
      if (plugin != null) ...['--ClientTransportPlugin', plugin],
      if (bridge != null && bridge!.isNotEmpty) ...[
        '--UseBridges',
        '1',
        '--Bridge',
        bridge!,
      ],
      ...flags,
    ];

    if (Platform.isIOS) {
      await const MethodChannel('tor').invokeMethod<void>('start', orders);
      developer.log(
        'Started the Tor thread inside the app',
        name: 'Tor.boot',
        level: 800,
      );
      return;
    }

    final peer = ReceivePort();
    final signal = Completer<void>();

    peer.listen((message) {
      if (message == 'ready') {
        developer.log(
          'Received completion signal from background proxy isolate',
          name: 'Tor.boot',
          level: 800,
        );
        if (!signal.isCompleted) signal.complete();
      } else if (message is String && message.startsWith('fail')) {
        final error = StateError(
          'Isolate execution failed with code: $message',
        );
        developer.log(
          'Background proxy isolate reported runtime failure',
          name: 'Tor.boot',
          level: 1000,
          error: error,
          stackTrace: StackTrace.current,
        );
        if (!signal.isCompleted) signal.completeError(error);
      }
    });

    isolate = await Isolate.spawn(spawn, [peer.sendPort, orders]);

    return signal.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        if (!signal.isCompleted) signal.complete();
      },
    );
  }

  static void spawn(List<dynamic> arguments) {
    final sender = arguments[0] as SendPort;

    developer.log(
      'Executing native process sequence inside spawned isolate',
      name: 'Tor.spawn',
      level: 800,
    );

    sender.send('ready');
    final code = Tor().run(arguments[1] as List<String>);
    if (code != 0) {
      developer.log(
        'Native process exited with non-zero status code',
        name: 'Tor.spawn',
        level: 1000,
      );
      sender.send('fail:$code');
    }
  }

  int run(List<String> orders) {
    developer.log(
      'Configuring security privileges and dynamic parameters',
      name: 'Tor.run',
      level: 800,
    );

    if (kReleaseMode && (Platform.isAndroid || Platform.isLinux)) {
      try {
        limited(4, 0, 0, 0, 0);
        developer.log(
          'Applied process memory restriction rules',
          name: 'Tor.run',
          level: 800,
        );
      } catch (error) {
        developer.log(
          'Failed to apply security restriction policy to runtime process',
          name: 'Tor.run',
          level: 500,
          error: error,
          stackTrace: StackTrace.current,
        );
      }
    }

    try {
      state = allocate();
    } catch (error) {
      developer.log(
        'Failed to allocate configuration memory handle',
        name: 'Tor.run',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
    }

    final line = ['tor', ...orders];
    final array = calloc<Pointer<Utf8>>(line.length);
    final list = <Pointer<Utf8>>[];

    for (var index = 0; index < line.length; index++) {
      final pointer = line[index].toNativeUtf8();
      array[index] = pointer;
      list.add(pointer);
    }

    int code = -1;
    try {
      if (state != nullptr && configure(state, line.length, array) == 0) {
        code = launch(state);
      } else {
        developer.log(
          'Native command line configuration rejected, refusing legacy fallback entrypoint',
          name: 'Tor.run',
          level: 1000,
          error: StateError('Embedded runtime configuration failed'),
          stackTrace: StackTrace.current,
        );
      }
      developer.log(
        'Native daemon execution loop finished',
        name: 'Tor.run',
        level: 800,
      );
    } catch (error) {
      developer.log(
        'Unhandled exception thrown during native daemon execution',
        name: 'Tor.run',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
    } finally {
      for (final pointer in list) {
        calloc.free(pointer);
      }
      calloc.free(array);
    }

    return code;
  }

  int pipe() => state == nullptr ? -1 : socket(state);

  void dispose() {
    if (state != nullptr) {
      free(state);
      state = nullptr;
      developer.log(
        'Released native configuration memory handle',
        name: 'Tor.dispose',
        level: 500,
      );
    }

    if (isolate != null) {
      isolate!.kill(priority: Isolate.immediate);
      isolate = null;
      developer.log(
        'Terminated background isolate hosting the embedded Tor daemon process',
        name: 'Tor.dispose',
        level: 500,
      );
    }
  }

  T use<T>(T Function(Tor) action) {
    try {
      return action(this);
    } finally {
      dispose();
    }
  }
}

class Tunnel {
  final Socket socket;
  final Stream<Uint8List> stream;

  Tunnel(this.socket, this.stream);
}

class Relay {
  final String fingerprint;
  String nickname;
  String address;
  String country;
  List<String> flags;

  Relay({
    required this.fingerprint,
    this.nickname = '',
    this.address = '',
    this.country = '',
    this.flags = const [],
  });
}

class Circuit {
  final String id;
  final String status;
  final String purpose;
  final String target;
  final DateTime? created;
  final List<Relay> path;

  Circuit({
    required this.id,
    required this.status,
    required this.purpose,
    required this.target,
    required this.created,
    required this.path,
  });

  factory Circuit.parse(String line) {
    final tokens = line.trim().split(RegExp(r'\s+'));
    final fields = <String, String>{};
    final path = <Relay>[];
    for (final token in tokens.skip(2)) {
      if (token.startsWith(r'$')) {
        for (final gap in token.split(',')) {
          final chunks = gap.substring(1).split(RegExp('[~=]'));
          path.add(
            Relay(
              fingerprint: chunks.first.toUpperCase(),
              nickname: chunks.length > 1 ? chunks[1] : '',
            ),
          );
        }
      } else if (token.contains('=')) {
        final index = token.indexOf('=');
        fields[token.substring(0, index)] = token.substring(index + 1);
      }
    }
    return Circuit(
      id: tokens.isNotEmpty ? tokens[0] : '',
      status: tokens.length > 1 ? tokens[1] : '',
      purpose: fields['PURPOSE'] ?? 'GENERAL',
      target: fields['REND_QUERY'] ?? '',
      created: DateTime.tryParse(fields['TIME_CREATED'] ?? ''),
      path: path,
    );
  }
}

class Sentinel {
  static Sentinel? keeper;
  static const FlutterSecureStorage vault = FlutterSecureStorage();

  final ValueNotifier<int> progress = ValueNotifier<int>(0);
  final Map<String, Relay> relays = {};

  Tor? circuit;
  Completer<void>? promise;
  Socket? link;
  StreamIterator<String>? flow;
  String? location;
  Future<void> gate = Future.value();
  ({String host, String secret})? served;

  static Sentinel summon() {
    keeper ??= Sentinel();
    return keeper!;
  }

  Future<void> load(String target) {
    if (promise != null) return promise!.future;
    location = target;
    promise = Completer<void>();
    guard();
    return promise!.future;
  }

  Future<void> guard() async {
    developer.log(
      'Beginning shared Tor daemon boot and control channel negotiation',
      name: 'Sentinel.guard',
      level: 800,
    );

    try {
      await assemble().timeout(const Duration(minutes: 3));

      developer.log(
        'Shared Tor daemon reported full bootstrap completion',
        name: 'Sentinel.guard',
        level: 800,
      );

      progress.value = 100;
      promise!.complete();
    } catch (error) {
      developer.log(
        'Failed to boot shared Tor daemon or negotiate control channel',
        name: 'Sentinel.guard',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );

      link?.destroy();
      link = null;
      flow = null;
      circuit?.dispose();
      circuit = null;

      progress.value = -1;
      promise!.completeError(error);
      promise = null;
    }
  }

  Future<void> assemble() async {
    final folder = Directory(location!);
    if (!await folder.exists()) await folder.create(recursive: true);
    if (Platform.isAndroid || Platform.isLinux || Platform.isMacOS) {
      grant(location!, 448);
    }

    final file = File(
      Platform.isIOS ? '$location/control' : '$location/control.sock',
    );

    final author = File('$location/process');
    if (circuit == null &&
        !(await author.exists() &&
            await author.readAsString() == '$pid' &&
            await file.exists())) {
      final remaining = File('$location/state');
      if (await remaining.exists()) await remaining.delete();

      if (await file.exists()) await file.delete();

      final stale = File('$location/cookie');
      if (await stale.exists()) await stale.delete();

      final saved = await bridges();
      circuit = Tor(
        path: location,
        flags: [
          if (!(await NetworkInterface.list(
                type: InternetAddressType.IPv4,
              )).any((face) => face.addresses.isNotEmpty) &&
              (await NetworkInterface.list()).isNotEmpty) ...[
            '--ClientUseIPv4',
            '0',
            '--ClientUseIPv6',
            '1',
          ],
          if (saved.enabled && saved.lines.isNotEmpty) ...[
            '--UseBridges',
            '1',
            for (final line in saved.lines) ...['--Bridge', line],
          ],
        ],
      );
      unawaited(
        circuit!.start().catchError((error) {
          developer.log(
            'Background boot of the shared Tor daemon reported failure',
            name: 'Sentinel.assemble',
            level: 1000,
            error: error,
            stackTrace: StackTrace.current,
          );
        }),
      );
      await author.writeAsString('$pid');
    }

    if (!await file.exists()) {
      if (FileSystemEntity.isWatchSupported) {
        await folder
            .watch(events: FileSystemEvent.create)
            .firstWhere((event) => event.path == file.path);
      } else {
        while (!await file.exists()) {
          await Future.delayed(const Duration(milliseconds: 200));
        }
      }
    }

    if (link == null) {
      var round = 0;
      while (link == null) {
        try {
          link = Platform.isIOS
              ? await Socket.connect(
                  InternetAddress.loopbackIPv4,
                  int.parse(
                    RegExp(
                      r':(\d+)',
                    ).firstMatch(await file.readAsString())!.group(1)!,
                  ),
                )
              : await Socket.connect(
                  InternetAddress(file.path, type: InternetAddressType.unix),
                  0,
                );
        } catch (error) {
          round += 1;
          if (round >= 10) {
            if (circuit == null && await author.exists()) await author.delete();
            rethrow;
          }
          await Future.delayed(const Duration(milliseconds: 200));
        }
      }

      flow = StreamIterator<String>(
        link!
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter()),
      );

      final token = File('$location/cookie');
      for (var round = 0; round < 50 && !await token.exists(); round++) {
        await Future.delayed(const Duration(milliseconds: 100));
      }
      if (Platform.isAndroid || Platform.isLinux || Platform.isMacOS) {
        grant(token.path, 384);
      }
      await sort(
        'AUTHENTICATE ${(await token.readAsBytes()).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join()}',
      );
    }

    while (true) {
      final phase = int.parse(
        RegExp(
          r'PROGRESS=(\d+)',
        ).firstMatch(await sort('GETINFO status/bootstrap-phase'))!.group(1)!,
      );
      if (phase == 100) return;
      progress.value = phase;
      await Future.delayed(const Duration(milliseconds: 500));
    }
  }

  Future<void> erase() async {
    if (link == null) return;
    try {
      await sort('SIGNAL NEWNYM');
    } catch (_) {}
  }

  Future<void> cancel(String address) async {
    final server = address.replaceAll('.onion', '');
    if (served?.host == server) served = null;
    if (link == null) return;
    try {
      await sort('DEL_ONION $server');
      developer.log(
        'Withdrew onion service endpoint from the network',
        name: 'Sentinel.retract',
        level: 800,
      );
    } catch (error) {
      developer.log(
        'Failed to withdraw onion service endpoint from the network',
        name: 'Sentinel.retract',
        level: 900,
        error: error,
        stackTrace: StackTrace.current,
      );
    }
  }

  Future<({bool enabled, List<String> lines})> bridges() async {
    try {
      final raw = await vault.read(key: 'bridges');
      if (raw == null) return (enabled: false, lines: <String>[]);
      final data = jsonDecode(raw) as Map<String, dynamic>;
      return (
        enabled: data['enabled'] == true,
        lines: List<String>.from(data['lines'] as List? ?? const []),
      );
    } catch (error) {
      developer.log(
        'Failed to read saved bridge configuration',
        name: 'Sentinel.bridges',
        level: 900,
        error: error,
      );
      return (enabled: false, lines: <String>[]);
    }
  }

  Future<bool> bridge(bool enabled, List<String> lines) async {
    await vault.write(
      key: 'bridges',
      value: jsonEncode({'enabled': enabled, 'lines': lines}),
    );
    if (link == null || progress.value != 100) return false;
    if (enabled && lines.isNotEmpty) {
      await sort(
        'SETCONF UseBridges=1 ${lines.map((line) => 'Bridge="$line"').join(' ')}',
      );
    } else {
      await sort('SETCONF UseBridges=0');
      await sort('RESETCONF Bridge');
    }
    return true;
  }

  static String? clean(String line) {
    var text = line.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (text.toLowerCase().startsWith('bridge ')) text = text.substring(7);
    return RegExp(
          r'^(obfs4 )?(\d{1,3}(\.\d{1,3}){3}|\[[0-9a-fA-F:]+\]):\d{1,5} [0-9A-Fa-f]{40}( \S+)*$',
        ).hasMatch(text)
        ? text
        : null;
  }

  Future<({String version, int read, int written})> vitals() async {
    final reply = await sort('GETINFO version traffic/read traffic/written');
    String value(String key) =>
        RegExp('$key=(\\S+)').firstMatch(reply)?.group(1) ?? '';
    return (
      version: value('version'),
      read: int.tryParse(value('traffic/read')) ?? 0,
      written: int.tryParse(value('traffic/written')) ?? 0,
    );
  }

  Future<List<Circuit>> circuits() async {
    final built = (await sort('GETINFO circuit-status'))
        .split('\n')
        .map((line) => line.trim())
        .where(
          (line) => line.isNotEmpty && line != '.' && !line.startsWith('250'),
        )
        .map(Circuit.parse)
        .where((item) => item.status == 'BUILT' && item.path.isNotEmpty)
        .toList();

    for (final relay in built.expand((item) => item.path)) {
      final known = relays[relay.fingerprint];
      if (known != null) {
        relay
          ..nickname = relay.nickname.isEmpty ? known.nickname : relay.nickname
          ..address = known.address
          ..country = known.country
          ..flags = known.flags;
        continue;
      }
      try {
        for (final row in (await sort(
          'GETINFO ns/id/${relay.fingerprint}',
        )).split('\n')) {
          final chunks = row.trim().split(' ');
          if (chunks.first == 'r') {
            final at = chunks.indexWhere(
              (chunk) => RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(chunk),
            );
            if (relay.nickname.isEmpty && chunks.length > 1) {
              relay.nickname = chunks[1];
            }
            if (at > 0 && at + 1 < chunks.length) {
              relay.address = '${chunks[at]}:${chunks[at + 1]}';
            }
          }
          if (chunks.first == 's') relay.flags = chunks.skip(1).toList();
        }
        if (relay.address.isNotEmpty) {
          final position = await sort(
            'GETINFO ip-to-country/${relay.address.split(':').first}',
          );
          final code = RegExp(r'=([a-z?]{2})').firstMatch(position)?.group(1);
          if (code != null && code != '??') relay.country = code;
        }
      } catch (_) {}
      relays[relay.fingerprint] = relay;
    }
    return built;
  }

  Future<String> sort(String needed) {
    final reply = gate.then((_) async {
      if (link == null || flow == null) {
        throw StateError('Tor control channel is not connected');
      }
      link!.write('$needed\r\n');
      await link!.flush();

      final buffer = StringBuffer();
      var data = false;
      while (await flow!.moveNext()) {
        final line = flow!.current;
        buffer.writeln(line);
        if (data) {
          if (line == '.') data = false;
          continue;
        }
        if (line.length >= 4 && line[3] == '+') {
          data = true;
          continue;
        }
        if (line.length >= 4 && line[3] == ' ') break;
      }
      final reply = buffer.toString();

      if (!reply.trim().split('\n').last.startsWith('250')) {
        final error = StateError(
          'Control channel command rejected: ${needed.split(' ').first} -> ${reply.trim()}',
        );
        developer.log(
          'Control channel rejected an issued command during negotiation',
          name: 'Sentinel.order',
          level: 1000,
          error: error,
          stackTrace: StackTrace.current,
        );
        throw error;
      }
      return reply;
    });
    gate = reply.then<void>((_) {}, onError: (_) {});
    return reply;
  }

  Future<void> renew(bool legacy) async {
    try {
      await sort('SETCONF DisableNetwork=1');
      await sort(
        'SETCONF DisableNetwork=0 ClientUseIPv4=${legacy ? 1 : 0} ClientUseIPv6=${legacy ? 0 : 1}',
      );
    } catch (error) {
      developer.log(
        'Control channel is gone, attaching to the Tor daemon again',
        name: 'Sentinel.renew',
        level: 900,
        error: error,
      );
      if (location == null || progress.value != 100) return;
      link?.destroy();
      link = null;
      flow = null;
      promise = null;
      await load(location!);
    }
  }

  Future<void> publish(String target, String host, String secret) async {
    await load(target);
    if (served?.host == host) return;
    served = (host: host, secret: secret);
    try {
      await restore();
    } catch (_) {
      served = null;
      rethrow;
    }
  }

  Future<bool> alive() async =>
      (await sort('GETINFO orconn-status')).contains(' CONNECTED');

  Future<void> restore() async {
    final last = served;
    if (last == null) return;
    if ((await sort('GETINFO onions/detached')).contains(last.host)) {
      await sort('DEL_ONION ${last.host}');
    }
    if (served != last) return;
    final reply = await sort(
      'ADD_ONION ED25519-V3:${last.secret} Port=80,127.0.0.1:8080 Flags=Detach',
    );
    if (!reply.contains('ServiceID=${last.host}')) {
      throw StateError('Tor published another address than the expected one');
    }
    await erase();
    developer.log(
      'Published the onion service',
      name: 'Sentinel.restore',
      level: 800,
    );
  }
}

String blob(String text) {
  if (text.length < 128) {
    throw ArgumentError('Input payload below key minimum length');
  }

  final raw = Uint8List(64);
  for (var index = 0; index < 64; index++) {
    raw[index] = int.parse(text.substring(index * 2, index * 2 + 2), radix: 16);
  }

  final seed = raw.sublist(0, 32);
  final data = Uint8List.fromList(sha512.convert(seed).bytes);
  data[0] &= 248;
  data[31] &= 127;
  data[31] |= 64;

  final output = base64.encode(data);

  raw.fillRange(0, raw.length, 0);
  seed.fillRange(0, seed.length, 0);
  data.fillRange(0, data.length, 0);

  return output;
}
