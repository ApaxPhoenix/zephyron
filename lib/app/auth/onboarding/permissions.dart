import 'dart:async';
import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:zephyron/widgets/frame/panel.dart';
import 'package:zephyron/services/transport/alerts.dart';

class Permissions extends StatefulWidget {
  final VoidCallback next;

  const Permissions({super.key, required this.next});

  @override
  State<Permissions> createState() => _Permissions();
}

class _Permissions extends State<Permissions> {
  bool busy = false;

  Future<void> grant() async {
    setState(() => busy = true);
    try {
      final granted = await Alerts.grant();
      developer.log(
        'Notification permission answered: ${granted ? 'allowed' : 'not allowed'}',
        name: '_Permissions.allow',
        level: 800,
      );
    } finally {
      if (mounted) {
        setState(() => busy = false);
        widget.next();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Panel(
      image: 'notification',
      title: 'Turn on notifications',
      text:
          'Know when someone writes to you. Notifications only say who sent '
          'a message and how many, never what it says.',
      actions: [
        ElevatedButton(
          onPressed: busy ? null : () => unawaited(grant()),
          child: busy
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Allow notifications'),
        ),
      ],
    );
  }
}
