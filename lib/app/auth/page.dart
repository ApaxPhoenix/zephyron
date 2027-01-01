import 'dart:async';
import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:zephyron/app/auth/login.dart';
import 'package:zephyron/app/auth/signup.dart';
import 'package:zephyron/services/store/session.dart';

class Auth extends StatefulWidget {
  const Auth({super.key});

  @override
  State<Auth> createState() => _Auth();
}

class _Auth extends State<Auth> {
  PageController? controller;

  @override
  void initState() {
    super.initState();
    unawaited(settle());
  }

  Future<void> settle() async {
    var known = false;
    try {
      known = (await Session.list()).isNotEmpty;
    } catch (error) {
      developer.log(
        'Failed to check for identities on this phone',
        name: '_Auth.settle',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
    }
    if (!mounted) return;
    setState(() => controller = PageController(initialPage: known ? 1 : 0));
  }

  void move(int page) {
    FocusScope.of(context).unfocus();
    controller?.animateToPage(
      page,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (controller == null) return const Scaffold();
    return PageView(
      controller: controller,
      children: [
        Signup(unlock: () => move(1)),
        Login(register: () => move(0)),
      ],
    );
  }

  @override
  void dispose() {
    controller?.dispose();
    super.dispose();
  }
}
