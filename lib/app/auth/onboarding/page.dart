import 'dart:async';
import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:zephyron/app/auth/onboarding/details.dart';
import 'package:zephyron/app/auth/onboarding/permissions.dart';
import 'package:zephyron/services/store/session.dart';

class Onboarding extends StatefulWidget {
  final String? name;
  final String? passphrase;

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
    expiry = Session.expired.stream.listen((_) {
      if (!mounted) return;
      Navigator.of(context).pushNamedAndRemoveUntil('/auth', (route) => false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      Permissions(
        next: () => controller.nextPage(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        ),
      ),
      Details(
        name: widget.name,
        passphrase: widget.passphrase,
        seed: widget.seed,
        done: () {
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
        },
      ),
    ];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (result, _) {
        if (!result && index > 0) {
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
