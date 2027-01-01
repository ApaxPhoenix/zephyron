import 'dart:async';
import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:record/record.dart';
import 'package:zephyron/widgets/frame/panel.dart';
import 'package:zephyron/services/media/explorer.dart';

class Consent extends StatefulWidget {
  final String image;
  final String title;
  final String text;

  final String action;

  final String refused;

  final Future<bool> Function() check;

  final Future<bool> Function() ask;

  const Consent({
    super.key,
    required this.image,
    required this.title,
    required this.text,
    required this.action,
    required this.refused,
    required this.check,
    required this.ask,
  });

  static Future<bool> listen({required bool request}) async {
    final recorder = AudioRecorder();
    try {
      return await recorder.hasPermission(request: request);
    } finally {
      try {
        await recorder.dispose();
      } catch (_) {}
    }
  }

  static bool granted(LocationPermission status) =>
      status == LocationPermission.whileInUse ||
      status == LocationPermission.always;

  static final Consent microphone = Consent(
    image: 'microphone',
    title: 'Let them hear you',
    text:
        'The microphone is used for voice messages, calls and voice rooms, '
        'and only while you use one of them. Your voice is encrypted before '
        'it leaves this phone.',
    action: 'Allow microphone',
    refused: 'The microphone is off for Zephyron.',
    check: () => listen(request: false),
    ask: () => listen(request: true),
  );

  static final Consent camera = Consent(
    image: 'camera',
    title: 'Take a photo',
    text:
        'The camera is used for the photos you choose to take here, and never '
        'on its own. They are encrypted before they leave this phone.',
    action: 'Allow camera',
    refused: 'The camera is off for Zephyron.',
    check: () => Explorer.camera(ask: false),
    ask: () => Explorer.camera(ask: true),
  );

  static final Consent location = Consent(
    image: 'location',
    title: 'Find yourself on the map',
    text:
        'Your location puts you on the offline map. It stays on this phone: '
        'nobody is sent where you are, not even your trustees.',
    action: 'Allow location',
    refused: 'Location is off for Zephyron.',
    check: () async => granted(await Geolocator.checkPermission()),
    ask: () async => granted(await Geolocator.requestPermission()),
  );

  Future<bool> fetch(BuildContext context) async {
    try {
      if (await check()) return true;
    } catch (error) {
      developer.log(
        'Could not check for a permission',
        name: 'Consent.obtain',
        level: 800,
        error: error,
      );
      return true;
    }
    if (!context.mounted) return false;
    return await Navigator.of(context, rootNavigator: true).push<bool>(
          MaterialPageRoute(fullscreenDialog: true, builder: (_) => this),
        ) ??
        false;
  }

  @override
  State<Consent> createState() => _Consent();
}

class _Consent extends State<Consent> with WidgetsBindingObserver {
  bool busy = false;
  bool refused = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && refused) unawaited(check());
  }

  Future<void> check() async {
    try {
      if (await widget.check() && mounted) Navigator.of(context).pop(true);
    } catch (_) {}
  }

  Future<void> grant() async {
    setState(() => busy = true);
    var allowed = false;
    try {
      allowed = await widget.ask();
    } catch (error) {
      developer.log(
        'Could not ask for a permission',
        name: '_Consent.allow',
        level: 1000,
        error: error,
      );
    }
    if (!mounted) return;
    if (allowed) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        busy = false;
        refused = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Panel(
      image: widget.image,
      title: widget.title,
      text: refused
          ? '${widget.refused} You can turn it on in your phone\'s settings.'
          : widget.text,
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Not now'),
        ),
        const SizedBox(height: 8),
        ElevatedButton(
          onPressed: busy
              ? null
              : () =>
                    unawaited(refused ? Geolocator.openAppSettings() : grant()),
          child: busy
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(refused ? 'Open settings' : widget.action),
        ),
      ],
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
