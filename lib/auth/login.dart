import 'dart:async';
import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:zephyron/auth/onion.dart';
import 'package:zephyron/enums.dart';
import 'package:zephyron/services/passkey.dart';
import 'package:zephyron/sql/session.dart';

class Login extends StatefulWidget {
  /// Called when the person has no identity yet and wants to create one.
  final VoidCallback? register;

  const Login({super.key, this.register});

  @override
  State<Login> createState() => _Login();
}

class _Login extends State<Login> {
  final GlobalKey<FormState> key = GlobalKey<FormState>();
  final TextEditingController passphrase = TextEditingController();
  bool obscured = true;
  bool loading = false;
  String? warning;

  /// What went wrong unlocking with a passkey, shown apart from the
  /// passphrase field the person never touched.
  String? trouble;

  /// Whether the chosen identity can be unlocked with a passkey.
  bool quick = false;
  List<String> identities = [];
  String? selection;
  Duration? quarantine;
  Timer? countdown;

  @override
  void initState() {
    super.initState();
    unawaited(hydrate());
  }

  Future<void> hydrate() async {
    try {
      final roster = await Session.sessions();
      if (mounted) {
        setState(() {
          identities = roster;
          selection = roster.isNotEmpty ? roster.first : null;
        });
      }
      await refresh();
      await recall();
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

  Future<void> refresh() async {
    countdown?.cancel();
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
        countdown = Timer.periodic(const Duration(seconds: 1), (ticker) async {
          final updated = await Session.quarantine(name);
          if (!mounted) {
            ticker.cancel();
            return;
          }
          setState(() => quarantine = updated);
          if (updated == null) ticker.cancel();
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

  /// Checks whether the chosen identity has a passkey this phone can use.
  Future<void> recall() async {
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

      await enter(passphrase.text);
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

  /// Unlocks with the passphrase the phone's passkey holds, once the person
  /// proves it is them.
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
    await enter(held, sealed: true);
  }

  /// Opens the chosen identity with [pass]. A [sealed] one came from the
  /// passkey, so what goes wrong is said apart from the passphrase field.
  Future<void> enter(String pass, {bool sealed = false}) async {
    void report(String text) {
      if (sealed) {
        trouble = text;
      } else {
        warning = text;
      }
    }

    // The tries left before a passkey's attempt, to tell a wrong passphrase
    // from any other failure.
    int? before;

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

      if (sealed) before = await Session.left(target);
      final identity = await Session.open(target, pass);

      developer.log(
        'Database decryption completed successfully',
        name: '_Login.unlockDatabase',
        level: 800,
      );

      // Going online can take a while, so it carries on in the background and
      // never holds the person at this screen.
      unawaited(announce(identity));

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

      final destroyed = selection;
      if (mounted) {
        setState(() {
          report(
            'Too many wrong passphrases. This identity has been erased from this device.',
          );
          quick = false;
          if (destroyed != null) {
            identities.remove(destroyed);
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
          report(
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
          () => report(
            'Too many wrong passphrases. Try again in '
            '${pause(error.remaining)}.',
          ),
        );
      }
      await refresh();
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

      // A passkey holding a passphrase that no longer works would only use
      // up tries, so it goes.
      final stale =
          sealed &&
          target != null &&
          remaining != null &&
          before != null &&
          remaining < before;
      if (stale) await Passkey.forget(target);

      if (mounted) {
        setState(() {
          if (stale) quick = false;
          report(
            remaining != null
                ? 'That passphrase didn\'t work. You have $remaining '
                      '${remaining == 1 ? 'try' : 'tries'} left before this '
                      'identity is erased from this device.'
                : 'That passphrase didn\'t work.',
          );
        });
      }
      await refresh();
    } finally {
      if (mounted) {
        setState(() => loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    try {
      final theme = Theme.of(context);
      final locked = quarantine != null;

      return Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Image.asset('assets/logo.png', width: 100, height: 100),
                    // SizedBox(height: MediaQuery.of(context).size.height * 0.05),
                    // A long press starts the panic wipe countdown, for when
                    // someone takes the phone before it is unlocked.
                    GestureDetector(
                      onLongPress: () =>
                          Navigator.of(context).pushNamed('/panic'),
                      child: Text(
                        'Welcome back',
                        style: theme.textTheme.headlineSmall,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Enter your passphrase to unlock your identity and messages on this phone.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Form(
                      key: key,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Identity', style: theme.textTheme.titleMedium),
                          const SizedBox(height: 8),
                          identities.isEmpty
                              ? Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                      color: theme.dividerColor,
                                    ),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'There are no identities on this phone yet.',
                                      ),
                                      if (widget.register != null) ...[
                                        const SizedBox(height: 8),
                                        TextButton(
                                          onPressed: widget.register,
                                          child: const Text(
                                            'Create your first identity',
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                )
                              : DropdownButtonFormField<String>(
                                  initialValue: selection,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    hintText: 'Choose an identity',
                                  ),
                                  items: identities
                                      .map(
                                        (entry) => DropdownMenuItem(
                                          value: entry,
                                          child: Text(
                                            entry,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: loading
                                      ? null
                                      : (value) {
                                          setState(() {
                                            selection = value;
                                            warning = null;
                                            trouble = null;
                                            quick = false;
                                          });
                                          unawaited(refresh());
                                          unawaited(recall());
                                        },
                                ),
                          const SizedBox(height: 24),
                          Text(
                            'Passphrase',
                            style: theme.textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            controller: passphrase,
                            obscureText: obscured,
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) {
                              if (!loading && selection != null && !locked) {
                                unawaited(unlock());
                              }
                            },
                            decoration: InputDecoration(
                              hintText: 'Enter your passphrase',
                              errorMaxLines: 3,
                              suffixIcon: IconButton(
                                tooltip: obscured ? 'Show' : 'Hide',
                                icon: Icon(
                                  obscured
                                      ? Icons.visibility
                                      : Icons.visibility_off,
                                ),
                                onPressed: () =>
                                    setState(() => obscured = !obscured),
                              ),
                            ),
                            autovalidateMode:
                                AutovalidateMode.onUserInteraction,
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
                          if (locked) ...[
                            const SizedBox(height: 12),
                            Text(
                              'Too many wrong passphrases. Try again in '
                              '${pause(quarantine!)}.',
                              style: TextStyle(color: theme.colorScheme.error),
                            ),
                          ],
                          const SizedBox(height: 24),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              onPressed:
                                  (loading || selection == null || locked)
                                  ? null
                                  : () => unawaited(unlock()),
                              child: loading
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text('Unlock'),
                            ),
                          ),
                          if (quick) ...[
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: (loading || locked)
                                    ? null
                                    : () => unawaited(recover()),
                                icon: const Icon(Icons.fingerprint, size: 20),
                                label: const Text('Unlock with passkey'),
                              ),
                            ),
                          ],
                          if (trouble != null) ...[
                            const SizedBox(height: 12),
                            Text(
                              trouble!,
                              style: TextStyle(color: theme.colorScheme.error),
                            ),
                          ],
                          if (widget.register != null &&
                              identities.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Center(
                              child: TextButton(
                                onPressed: loading ? null : widget.register,
                                child: const Text(
                                  'New here? Create an identity',
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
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
      countdown?.cancel();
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
