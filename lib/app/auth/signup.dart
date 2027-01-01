import 'dart:async';
import 'dart:developer' as developer;
import 'package:bip39/bip39.dart' as bip39;
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/check_circle.dart';
import 'package:flutter_solar_icons/bold_duotone/eye.dart';
import 'package:flutter_solar_icons/bold_duotone/eye_closed.dart';
import 'package:flutter_solar_icons/linear/circle.dart';
import 'package:zephyron/app/auth/entry.dart';
import 'package:zephyron/models/person/identity.dart';
import 'package:zephyron/services/store/database.dart';
import 'package:zephyron/services/store/session.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/widgets/frame/sign.dart';

class Signup extends StatefulWidget {
  final VoidCallback? unlock;

  const Signup({super.key, this.unlock});

  @override
  State<Signup> createState() => _Signup();
}

class _Signup extends State<Signup> {
  static final rules = [
    (
      label: '12 characters',
      test: RegExp(r'.{12}'),
      lack: 'Use at least 12 characters',
    ),
    (
      label: 'Uppercase',
      test: RegExp(r'[A-Z]'),
      lack: 'Add an uppercase letter',
    ),
    (
      label: 'Lowercase',
      test: RegExp(r'[a-z]'),
      lack: 'Add a lowercase letter',
    ),
    (label: 'Number', test: RegExp(r'[0-9]'), lack: 'Add a number'),
    (
      label: 'Symbol',
      test: RegExp(r'[!@#$%^&*(),.?":{}|<>]'),
      lack: 'Add a symbol, like ! @ # \$',
    ),
  ];

  final GlobalKey<FormState> key = GlobalKey<FormState>();
  final TextEditingController name = TextEditingController();
  final TextEditingController passphrase = TextEditingController();
  final TextEditingController confirmation = TextEditingController();

  bool hidden = true;
  bool accepted = false;
  bool busy = false;
  String? seed;
  String? warning;
  List<String> existing = [];

  @override
  void initState() {
    super.initState();
    try {
      seed = bip39.generateMnemonic();
      developer.log(
        'Generated new mnemonic seed phrase for identity creation',
        name: '_Signup.initState',
        level: 800,
      );
    } catch (error) {
      developer.log(
        'Failed to generate random mnemonic seed phrase via BIP-39',
        name: '_Signup.initState',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
    }
    unawaited(load());
  }

  Future<void> load() async {
    try {
      final roster = await Session.list();
      if (mounted) setState(() => existing = roster);
      developer.log(
        'Loaded existing identity roster for label uniqueness validation',
        name: '_Signup.hydrate',
        level: 800,
      );
    } catch (error) {
      developer.log(
        'Failed to load existing identity roster for label uniqueness validation',
        name: '_Signup.hydrate',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
    }
  }

  Future<void> create() async {
    final navigator = Navigator.of(context);

    try {
      if (!key.currentState!.validate()) {
        developer.log(
          'Identity creation form validation failed due to invalid user input',
          name: '_Signup.identity',
          level: 900,
        );
        return;
      }

      developer.log(
        'Starting identity generation workflow',
        name: '_Signup.identity',
        level: 800,
      );

      final words = seed!;
      final label = name.text.trim();

      setState(() {
        busy = true;
        warning = null;
      });

      final roster = await Session.list();
      if (roster.contains(label)) {
        if (mounted) {
          setState(() {
            existing = roster;
            warning = null;
          });
          key.currentState?.validate();
        }
        return;
      }

      const limit = 3;
      var round = 0;
      Object? cause;
      Identity? peer;

      while (round < limit) {
        round += 1;
        try {
          final created = await compute(
            (String seed) => Identity.parse(seed),
            words,
          );

          if (created.private.length != 128) {
            throw StateError('Invalid key length: expected 128 hex chars');
          }

          await Session.compose(label, passphrase.text, created, words);

          developer.log(
            'Completed identity creation and session composition successfully',
            name: '_Signup.identity',
            level: 800,
          );

          peer = created;
          cause = null;
          break;
        } catch (error) {
          cause = error;
          developer.log(
            'Attempt $round of $limit failed during identity creation',
            name: '_Signup.identity',
            level: 1000,
            error: error,
            stackTrace: StackTrace.current,
          );

          await Session.dispose();

          if (round < limit) {
            await Future.delayed(Duration(seconds: round));
          }
        }
      }

      if (cause == null && peer != null) {
        if (mounted) {
          navigator.pushNamedAndRemoveUntil(
            '/auth/onboarding',
            (route) => false,
            arguments: {
              'name': label,
              'passphrase': passphrase.text,
              'seed': words,
            },
          );
        }
        return;
      }

      developer.log(
        'Exhausted all retry attempts, discarding the partially created local database',
        name: '_Signup.identity',
        level: 1200,
        error: cause,
        stackTrace: StackTrace.current,
      );

      try {
        await Database.erase(label);
        await Session.erase(label);
      } catch (error) {
        developer.log(
          'Failed to delete local database after exhausting retry attempts',
          name: '_Signup.identity',
          level: 1000,
          error: error,
          stackTrace: StackTrace.current,
        );
      }

      if (mounted) {
        setState(
          () => warning =
              'We couldn\'t save your identity on this device, so nothing was created. Please try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Widget heading(BuildContext context, String title, [String? note]) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          if (note != null) ...[
            const SizedBox(height: 2),
            Text(
              note,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    try {
      return Entry(
        image: 'identity',
        title: 'Create your identity',
        text:
            'No email, no phone number, no account on a server. '
            'Your identity is a private key that lives only on this phone.',
        child: Form(
          key: key,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              heading(
                context,
                'Name this identity',
                'Only you will see it, and only on this device.',
              ),
              TextFormField(
                controller: name,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  hintText: 'e.g. Personal, Work, Alias',
                ),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: (input) {
                  final trimmed = input?.trim() ?? '';
                  if (trimmed.isEmpty) {
                    return 'Give this identity a name';
                  }
                  if (trimmed.length > 64) {
                    return 'Keep the name under 64 characters';
                  }
                  if (existing.contains(trimmed)) {
                    return 'You already have an identity with this name';
                  }
                  return null;
                },
                onChanged: (input) {
                  if (warning != null) {
                    setState(() => warning = null);
                  }
                },
              ),
              const SizedBox(height: 24),
              heading(
                context,
                'Choose a passphrase',
                'Unlocks this identity on this phone every time you open the app.',
              ),
              TextFormField(
                controller: passphrase,
                obscureText: hidden,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  hintText: 'At least 12 characters',
                  errorMaxLines: 3,
                  suffixIcon: IconButton(
                    tooltip: hidden ? 'Show' : 'Hide',
                    icon: Sign(
                      hidden
                          ? const EyeBoldDuotoneIcon()
                          : const EyeClosedBoldDuotoneIcon(),
                    ),
                    onPressed: () => setState(() => hidden = !hidden),
                  ),
                ),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                onChanged: (input) => setState(() => warning = null),
                validator: (input) {
                  if (input == null || input.isEmpty) {
                    return 'Choose a passphrase';
                  }
                  for (final rule in rules) {
                    if (!rule.test.hasMatch(input)) {
                      return rule.lack;
                    }
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final rule in rules)
                    Rule(
                      rule.label,
                      known: rule.test.hasMatch(passphrase.text),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              heading(context, 'Confirm your passphrase'),
              TextFormField(
                controller: confirmation,
                obscureText: hidden,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  hintText: 'Type it once more',
                ),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: (input) {
                  if (input != passphrase.text) {
                    return 'The passphrases don\'t match';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              CheckboxListTile(
                tileColor: Theme.of(context).colorScheme.surfaceContainer,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Palette.block),
                ),
                contentPadding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
                controlAffinity: ListTileControlAffinity.leading,
                title: Text.rich(
                  TextSpan(
                    text: 'I understand ',
                    style: Theme.of(context).textTheme.bodyMedium,
                    children: const [
                      TextSpan(
                        text: 'no server keeps a copy',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      TextSpan(
                        text:
                            '. If I lose both my passphrase and my recovery words, '
                            'my identity and messages can\'t be recovered.',
                      ),
                    ],
                  ),
                ),
                value: accepted,
                onChanged: busy
                    ? null
                    : (input) => setState(() => accepted = input ?? false),
              ),
              if (warning != null) ...[
                const SizedBox(height: 12),
                Text(
                  warning!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: accepted && !busy && seed != null
                      ? () => unawaited(create())
                      : null,
                  child: busy
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Create identity'),
                ),
              ),
              if (widget.unlock != null) ...[
                const SizedBox(height: 8),
                Center(
                  child: TextButton(
                    onPressed: busy ? null : widget.unlock,
                    child: const Text('Already have an identity? Unlock it'),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    } catch (error) {
      developer.log(
        'Failed to build Signup UI widget tree',
        name: 'Signup.build',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
      return const SizedBox.shrink();
    }
  }

  @override
  void dispose() {
    try {
      name.clear();
      name.dispose();

      passphrase.clear();
      passphrase.dispose();

      confirmation.clear();
      confirmation.dispose();

      seed = null;
      warning = null;

      developer.log(
        'Disposed _Signup input controllers and state resources',
        name: '_Signup.dispose',
        level: 500,
      );
      super.dispose();
    } catch (error) {
      developer.log(
        'Failed to cleanly release input controllers during dispose',
        name: '_Signup.dispose',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
    }
  }
}

class Rule extends StatelessWidget {
  final String label;
  final bool known;

  const Rule(this.label, {super.key, required this.known});

  @override
  Widget build(BuildContext context) {
    final tone = known
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).colorScheme.onSurfaceVariant;

    return Semantics(
      checked: known,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.fromLTRB(8, 5, 10, 5),
        decoration: BoxDecoration(
          color: known
              ? Theme.of(context).colorScheme.surfaceContainerHigh
              : Theme.of(context).colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Sign(
              known
                  ? const CheckCircleBoldDuotoneIcon()
                  : const CircleLinearIcon(),
              size: 14,
              color: tone,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(color: tone),
            ),
          ],
        ),
      ),
    );
  }
}
