import 'dart:developer' as developer;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class Shield {
  static const MethodChannel link = MethodChannel('security');

  static Future<void> apply(bool on) async {
    try {
      await link.invokeMethod<void>('shield', on);
    } catch (error) {
      if (error is MissingPluginException) return;
      developer.log(
        'Failed to change screen security',
        name: 'Shield.apply',
        level: 900,
        error: error,
      );
    }
  }
}

class Curtain extends StatefulWidget {
  final Widget child;
  final ValueListenable<bool> enabled;

  const Curtain({super.key, required this.child, required this.enabled});

  @override
  State<Curtain> createState() => _Curtain();
}

class _Curtain extends State<Curtain> with WidgetsBindingObserver {
  bool away = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final hidden = state != AppLifecycleState.resumed;
    if (hidden != away) setState(() => away = hidden);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: widget.enabled,
      builder: (context, on, child) => Stack(
        fit: StackFit.expand,
        children: [
          child!,
          if (on && away)
            ColoredBox(
              key: const ValueKey('curtain'),
              color: Theme.of(context).colorScheme.surface,
              child: Center(
                child: SizedBox(
                  width: 32,
                  height: 32,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            ),
        ],
      ),
      child: widget.child,
    );
  }
}
