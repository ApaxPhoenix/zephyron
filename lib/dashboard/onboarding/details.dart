import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:zephyron/dashboard/onboarding/panel.dart';
import 'package:zephyron/enums.dart';
import 'package:zephyron/services/explorer.dart';
import 'package:zephyron/services/passkey.dart';

/// Offers a passkey for unlocking faster, and the recovery words to save.
class Details extends StatefulWidget {
  /// The identity just made, and the passphrase that unlocks it.
  final String? name;
  final String? passphrase;

  /// Its recovery words.
  final String? seed;

  /// Called when the person is done here.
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

  // Stepping back a page keeps what was done here.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(check());
  }

  /// Someone sent off to turn on a screen lock can set up a passkey as soon
  /// as they are back.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(check());
  }

  Future<void> check() async {
    final answer = await Passkey.support();
    if (mounted) setState(() => support = answer);
  }

  void say(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> download() async {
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
      // The button itself says so; a snackbar would cover the buttons.
      if (mounted && done) setState(() => saved = true);
    } catch (error) {
      developer.log(
        'Failed to save the recovery words',
        name: '_Details.download',
        level: 1000,
        error: error,
      );
      if (mounted) say('Couldn\'t save your recovery words. Try again.');
    }
  }

  Future<void> setup() async {
    final name = widget.name;
    final passphrase = widget.passphrase;
    if (name == null || passphrase == null) return finish();

    setState(() => busy = true);
    try {
      final made = await Passkey.enroll(name, passphrase);
      if (!mounted || !made) return;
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
        say('Couldn\'t set up a passkey. You can keep using your passphrase.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// Leaves for the dashboard, checking first that the recovery words were
  /// saved, since nowhere else offers them.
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
        await download();
        if (!saved) return;
      }
    }
    if (!mounted) return;
    // Shown on the way out, so it lands on the dashboard.
    if (sealed) say('Your passkey is ready.');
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
              onPressed: busy ? null : () => unawaited(download()),
              icon: Icon(
                saved ? Icons.check : Icons.download_outlined,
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
                : () => unawaited(offered ? setup() : finish()),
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
