import 'dart:async';
import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/eye.dart';
import 'package:flutter_solar_icons/bold_duotone/eye_closed.dart';
import 'package:flutter_solar_icons/bold_duotone/fingerprint.dart';
import 'package:zephyron/app/auth/entry.dart';
import 'package:zephyron/services/security/enums.dart';
import 'package:zephyron/services/security/passkey.dart';
import 'package:zephyron/services/store/session.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/widgets/form/picker.dart';
import 'package:zephyron/widgets/person/avatar.dart';
import 'package:zephyron/widgets/frame/sign.dart';

class Login extends StatefulWidget {
  final VoidCallback? register;

  const Login({super.key, this.register});

  @override
  State<Login> createState() => _Login();
}

class _Login extends State<Login> {
  final GlobalKey<FormState> key = GlobalKey<FormState>();
  final TextEditingController passphrase = TextEditingController();
  bool hidden = true;
  bool loading = false;
  String? warning;

  String? trouble;

  bool quick = false;
  List<String> identities = [];
  String? selection;
  Duration? quarantine;
  Timer? counter;

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load() async {
    try {
      final roster = await Session.list();
      if (mounted) {
        setState(() {
          identities = roster;
          selection = roster.isNotEmpty ? roster.first : null;
        });
      }
      await update();
      await restore();
      developer.log(
        'Loaded enrolled identity roster for login selector',
        name: '_Login.hydrate',
        level: 800,
      );
    } catch (error) {
      developer.log(
        'Failed to load enrolled identity roster for login selector',
        name: '_Login.hydrate',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
    }
  }

  Future<void> update() async {
    counter?.cancel();
    final name = selection;
    if (name == null) {
      if (mounted) setState(() => quarantine = null);
      return;
    }

    try {
      final remaining = await Session.quarantine(name);
      if (!mounted) return;
      setState(() => quarantine = remaining);

      if (remaining != null) {
        counter = Timer.periodic(const Duration(seconds: 1), (ticker) async {
          final next = await Session.quarantine(name);
          if (!mounted) {
            ticker.cancel();
            return;
          }
          setState(() => quarantine = next);
          if (next == null) ticker.cancel();
        });
      }
    } catch (error) {
      developer.log(
        'Failed to refresh quarantine countdown status for profile: $name',
        name: '_Login.refresh',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
    }
  }

  Future<void> restore() async {
    final name = selection;
    final ready =
        name != null &&
        await Passkey.enrolled(name) &&
        await Passkey.support() == Support.ready;
    if (mounted && selection == name) setState(() => quick = ready);
  }

  static String pause(Duration wait) {
    final seconds = wait.inSeconds + 1;
    if (seconds < 60) return '$seconds ${seconds == 1 ? 'second' : 'seconds'}';
    final minutes = (seconds / 60).ceil();
    return '$minutes ${minutes == 1 ? 'minute' : 'minutes'}';
  }

  Future<void> unlock() async {
    try {
      if (!key.currentState!.validate()) {
        developer.log(
          'Database decryption form validation failed due to invalid user input',
          name: '_Login.unlockDatabase',
          level: 900,
        );
        return;
      }

      await open(passphrase.text);
    } catch (error) {
      developer.log(
        'Failed to validate the unlock form',
        name: '_Login.unlockDatabase',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
    }
  }

  Future<void> recover() async {
    final target = selection;
    if (target == null) return;
    setState(() {
      loading = true;
      warning = null;
      trouble = null;
    });

    String? held;
    try {
      held = await Passkey.unlock(target);
    } on Forgotten {
      if (mounted) {
        setState(() {
          quick = false;
          trouble =
              'This phone no longer recognizes your passkey, as happens when a '
              'new fingerprint or face is added. Unlock with your passphrase.';
        });
      }
    } catch (error) {
      developer.log(
        'Failed to open the passphrase sealed to the passkey',
        name: '_Login.recover',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
      if (mounted) {
        setState(
          () => trouble =
              'Your passkey didn\'t work. Unlock with your passphrase instead.',
        );
      }
    }

    if (!mounted) return;
    if (held == null) {
      setState(() => loading = false);
      return;
    }
    await open(held, sealed: true);
  }

  Future<void> open(String pass, {bool sealed = false}) async {
    void send(String text) {
      if (sealed) {
        trouble = text;
      } else {
        warning = text;
      }
    }

    int? previous;

    try {
      developer.log(
        'Starting database decryption workflow',
        name: '_Login.unlockDatabase',
        level: 800,
      );

      final navigator = Navigator.of(context);
      final target = selection!;
      setState(() {
        loading = true;
        warning = null;
        trouble = null;
      });

      if (sealed) previous = await Session.left(target);
      final identity = await Session.open(target, pass);

      developer.log(
        'Database decryption completed successfully',
        name: '_Login.unlockDatabase',
        level: 800,
      );

      if (mounted) {
        navigator.pushNamedAndRemoveUntil(
          '/dashboard',
          (route) => false,
          arguments: identity,
        );
      }
    } on Annihilated catch (error) {
      developer.log(
        'Identity permanently annihilated after exceeding maximum failed unlock attempts',
        name: '_Login.unlockDatabase',
        level: 1200,
        error: error,
        stackTrace: StackTrace.current,
      );

      final removed = selection;
      if (mounted) {
        setState(() {
          send(
            'Too many wrong passphrases. This identity has been erased from this device.',
          );
          quick = false;
          if (removed != null) {
            identities.remove(removed);
          }
          selection = identities.isNotEmpty ? identities.first : null;
          quarantine = null;
        });
      }
    } on Purged catch (error) {
      developer.log(
        'Every identity purged after unlock attempts looked like an attack',
        name: '_Login.unlockDatabase',
        level: 1200,
        error: error,
        stackTrace: StackTrace.current,
      );

      if (mounted) {
        setState(() {
          send(
            'Those attempts looked like someone trying to break in. Every identity on this phone has been erased.',
          );
          quick = false;
          identities = [];
          selection = null;
          quarantine = null;
        });
      }
    } on Quarantined catch (error) {
      developer.log(
        'Identity temporarily quarantined after repeated failed unlock attempts',
        name: '_Login.unlockDatabase',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );

      if (mounted) {
        setState(
          () => send(
            'Too many wrong passphrases. Try again in '
            '${pause(error.remaining)}.',
          ),
        );
      }
      await update();
    } catch (error) {
      developer.log(
        'Failed to decrypt store with provided credentials',
        name: '_Login.unlockDatabase',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );

      final target = selection;
      final remaining = target != null ? await Session.left(target) : null;

      final expired =
          sealed &&
          target != null &&
          remaining != null &&
          previous != null &&
          remaining < previous;
      if (expired) await Passkey.erase(target);

      if (mounted) {
        setState(() {
          if (expired) quick = false;
          send(
            remaining != null
                ? 'That passphrase didn\'t work. You have $remaining '
                      '${remaining == 1 ? 'try' : 'tries'} left before this '
                      'identity is erased from this device.'
                : 'That passphrase didn\'t work.',
          );
        });
      }
      await update();
    } finally {
      if (mounted) {
        setState(() => loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    try {
      final lock = quarantine != null;

      return Entry(
        image: 'unlock',
        title: 'Welcome back',
        text:
            'Enter your passphrase to unlock your identity and messages on this phone.',
        hold: () => Navigator.of(context).pushNamed('/auth/panic'),
        child: Form(
          key: key,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Identity', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              identities.isEmpty
                  ? Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(Palette.block),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'There are no identities on this phone yet.',
                            textAlign: TextAlign.center,
                          ),
                          if (widget.register != null) ...[
                            const SizedBox(height: 8),
                            TextButton(
                              onPressed: widget.register,
                              child: const Text('Create your first identity'),
                            ),
                          ],
                        ],
                      ),
                    )
                  : Picker<String>(
                      value: selection,
                      hint: 'Choose an identity',
                      options: [for (final entry in identities) (entry, entry)],
                      leading: (entry) => Avatar(label: entry, size: 28),
                      pick: loading
                          ? null
                          : (value) {
                              setState(() {
                                selection = value;
                                warning = null;
                                trouble = null;
                                quick = false;
                              });
                              unawaited(update());
                              unawaited(restore());
                            },
                    ),
              const SizedBox(height: 24),
              Text(
                'Passphrase',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: passphrase,
                obscureText: hidden,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) {
                  if (!loading && selection != null && !lock) {
                    unawaited(unlock());
                  }
                },
                decoration: InputDecoration(
                  hintText: 'Enter your passphrase',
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
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Enter your passphrase';
                  }
                  return warning;
                },
                onChanged: (input) {
                  if (warning != null) {
                    setState(() => warning = null);
                  }
                },
              ),
              if (lock) ...[
                const SizedBox(height: 12),
                Text(
                  'Too many wrong passphrases. Try again in '
                  '${pause(quarantine!)}.',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: (loading || selection == null || lock)
                      ? null
                      : () => unawaited(unlock()),
                  child: loading
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Unlock'),
                ),
              ),
              if (quick) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: (loading || lock)
                        ? null
                        : () => unawaited(recover()),
                    icon: const FingerprintBoldDuotoneIcon(size: 20),
                    label: const Text('Unlock with passkey'),
                  ),
                ),
              ],
              if (trouble != null) ...[
                const SizedBox(height: 12),
                Text(
                  trouble!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              if (widget.register != null && identities.isNotEmpty) ...[
                const SizedBox(height: 8),
                Center(
                  child: TextButton(
                    onPressed: loading ? null : widget.register,
                    child: const Text('New here? Create an identity'),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    } catch (error) {
      developer.log(
        'Failed to build Login UI widget tree',
        name: 'Login.build',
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
      counter?.cancel();
      passphrase.clear();
      passphrase.dispose();

      developer.log(
        'Disposed _Login input controllers and state resources',
        name: '_Login.dispose',
        level: 500,
      );
      super.dispose();
    } catch (error) {
      developer.log(
        'Failed to release input text controllers cleanly during dispose',
        name: '_Login.dispose',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
    }
  }
}
