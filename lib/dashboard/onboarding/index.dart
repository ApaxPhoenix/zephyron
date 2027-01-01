import 'dart:async';
import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:zephyron/dashboard/onboarding/details.dart';
import 'package:zephyron/dashboard/onboarding/permissions.dart';
import 'package:zephyron/sql/session.dart';

/// What a new identity sees between being created and the dashboard, in
/// order: notifications first, then a passkey and the recovery words.
class Onboarding extends StatefulWidget {
  /// The identity just made, and the passphrase that unlocks it.
  final String? name;
  final String? passphrase;

  /// Its recovery words.
  final String? seed;

  const Onboarding({super.key, this.name, this.passphrase, this.seed});

  @override
  State<Onboarding> createState() => _Onboarding();
}

class _Onboarding extends State<Onboarding> {
  final PageController controller = PageController();
  StreamSubscription<void>? expiry;
  int index = 0;

  @override
  void initState() {
    super.initState();
    // The vault can lock while these pages are open, like anywhere else.
    expiry = Session.expired.stream.listen((_) {
      if (!mounted) return;
      Navigator.of(context).pushNamedAndRemoveUntil('/auth', (route) => false);
    });
  }

  void next() => controller.nextPage(
    duration: const Duration(milliseconds: 300),
    curve: Curves.easeInOut,
  );

  void done() {
    try {
      Navigator.of(context).pushNamedAndRemoveUntil(
        '/dashboard',
        (route) => false,
        arguments: Session.user,
      );
    } catch (error) {
      developer.log(
        'Failed to leave onboarding for the dashboard',
        name: '_Onboarding.done',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      Permissions(next: next),
      Details(
        name: widget.name,
        passphrase: widget.passphrase,
        seed: widget.seed,
        done: done,
      ),
    ];

    // Back steps through the pages instead of returning to registration,
    // since the identity already exists.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && index > 0) {
          controller.previousPage(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut,
          );
        }
      },
      child: PageView(
        controller: controller,
        physics: const NeverScrollableScrollPhysics(),
        onPageChanged: (page) => setState(() => index = page),
        children: pages,
      ),
    );
  }

  @override
  void dispose() {
    expiry?.cancel();
    controller.dispose();
    super.dispose();
  }
}
