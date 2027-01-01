import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/check_circle.dart';
import 'package:flutter_solar_icons/bold_duotone/download_minimalistic.dart';
import 'package:zephyron/widgets/frame/panel.dart';
import 'package:zephyron/services/security/enums.dart';
import 'package:zephyron/services/media/explorer.dart';
import 'package:zephyron/services/security/passkey.dart';
import 'package:zephyron/widgets/frame/sign.dart';

class Details extends StatefulWidget {
  final String? name;
  final String? passphrase;

  final String? seed;

  final VoidCallback done;

  const Details({
    super.key,
    this.name,
    this.passphrase,
    this.seed,
    required this.done,
  });

  @override
  State<Details> createState() => _Details();
}

class _Details extends State<Details>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  Support? support;
  bool busy = false;
  bool saved = false;
  bool sealed = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(check());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(check());
  }

  Future<void> check() async {
    final reply = await Passkey.support();
    if (mounted) setState(() => support = reply);
  }

  void warn(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> fetch() async {
    final seed = widget.seed;
    if (seed == null) return;
    final words = seed.split(' ').where((word) => word.isNotEmpty).toList();
    final name = widget.name;
    final text = StringBuffer()
      ..writeln('Zephyron recovery words${name == null ? '' : ' for $name'}')
      ..writeln();
    for (final entry in words.indexed) {
      text.writeln('${entry.$1 + 1}. ${entry.$2}');
    }
    text
      ..writeln()
      ..writeln(
        'Anyone with these words can restore this identity. Keep this file '
        'somewhere only you can reach, or write the words on paper and '
        'delete it.',
      );

    try {
      final done = await Explorer.save(
        'zephyron-recovery-words.txt',
        utf8.encode(text.toString()),
        mime: 'text/plain',
      );
      if (mounted && done) setState(() => saved = true);
    } catch (error) {
      developer.log(
        'Failed to save the recovery words',
        name: '_Details.download',
        level: 1000,
        error: error,
      );
      if (mounted) warn('Couldn\'t save your recovery words. Try again.');
    }
  }

  Future<void> start() async {
    final name = widget.name;
    final passphrase = widget.passphrase;
    if (name == null || passphrase == null) return finish();

    setState(() => busy = true);
    try {
      final created = await Passkey.enroll(name, passphrase);
      if (!mounted || !created) return;
      setState(() => sealed = true);
      await finish();
    } catch (error) {
      developer.log(
        'Failed to set up a passkey',
        name: '_Details.setup',
        level: 1000,
        error: error,
      );
      if (mounted) {
        warn('Couldn\'t set up a passkey. You can keep using your passphrase.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> finish() async {
    if (!saved && widget.seed != null) {
      final wanted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Save your recovery words?'),
          content: const Text(
            'They\'re the only way to restore your identity if you lose this '
            'phone or forget your passphrase, and this is the only place to '
            'save them.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Continue without'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Download'),
            ),
          ],
        ),
      );
      if (wanted == null || !mounted) return;
      if (wanted) {
        await fetch();
        if (!saved) return;
      }
    }
    if (!mounted) return;
    if (sealed) warn('Your passkey is ready.');
    widget.done();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    try {
      final offered = support == Support.ready && !sealed;

      final String title;
      final String text;
      if (support == Support.unsupported) {
        title = 'Save your recovery words';
        text =
            'They\'re the only way to restore your identity if you lose this '
            'phone or forget your passphrase. No server keeps a copy.';
      } else if (support == Support.unset) {
        title = 'Unlock faster with a passkey';
        text =
            'Turn on a screen lock in your phone\'s settings, then come back '
            'here to unlock with your fingerprint, face or PIN instead of '
            'your passphrase.';
      } else {
        title = 'Unlock faster with a passkey';
        text =
            'Use your fingerprint, face or screen lock instead of typing your '
            'passphrase. The key is made in this phone\'s secure hardware and '
            'never leaves it.';
      }

      return Panel(
        image: support == Support.unsupported ? 'phrase' : 'passkey',
        title: title,
        text: text,
        corner: offered
            ? TextButton(
                onPressed: busy ? null : () => unawaited(finish()),
                child: const Text('Skip'),
              )
            : null,
        actions: [
          if (widget.seed != null) ...[
            TextButton.icon(
              onPressed: busy ? null : () => unawaited(fetch()),
              icon: Sign(
                saved
                    ? const CheckCircleBoldDuotoneIcon()
                    : const DownloadMinimalisticBoldDuotoneIcon(),
                size: 18,
              ),
              label: Text(
                saved ? 'Recovery words saved' : 'Download recovery words',
              ),
            ),
            const SizedBox(height: 8),
          ],
          ElevatedButton(
            onPressed: busy || support == null
                ? null
                : () => unawaited(offered ? start() : finish()),
            child: busy
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(offered ? 'Set up passkey' : 'Continue'),
          ),
        ],
      );
    } catch (error) {
      developer.log(
        'Failed to build the passkey and recovery words page',
        name: 'Details.build',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
      return const SizedBox.shrink();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
