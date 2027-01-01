import 'dart:async';
import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/check_circle.dart';
import 'package:flutter_solar_icons/bold_duotone/trash_bin_trash.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/store/session.dart';

class Panic extends StatefulWidget {
  static const int grace = 5;

  const Panic({super.key});

  @override
  State<Panic> createState() => _Panic();
}

class _Panic extends State<Panic> {
  int left = Panic.grace;
  bool erasing = false;
  bool erased = false;
  Timer? ticker;

  @override
  void initState() {
    super.initState();
    ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (left <= 1) {
        ticker?.cancel();
        unawaited(erase());
      }
      if (mounted) setState(() => left -= 1);
    });
  }

  @override
  void dispose() {
    ticker?.cancel();
    super.dispose();
  }

  Future<void> erase() async {
    if (erasing) return;
    setState(() => erasing = true);
    try {
      await Courier.instance.stop();
      await Session.purge();
      await Session.dispose();
    } catch (error) {
      developer.log(
        'Panic wipe did not finish cleanly',
        name: 'Panic.wipe',
        level: 1200,
        error: error,
      );
    }
    if (!mounted) return;
    setState(() => erased = true);
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (mounted) {
      Navigator.of(context).pushNamedAndRemoveUntil('/auth', (_) => false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = (Panic.grace - left.clamp(0, Panic.grace)) / Panic.grace;

    return PopScope(
      canPop: !erasing,
      child: Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surface,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const Spacer(),
                SizedBox(
                  width: 168,
                  height: 168,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      TweenAnimationBuilder<double>(
                        tween: Tween(end: erasing ? 1 : progress),
                        duration: const Duration(milliseconds: 950),
                        builder: (context, value, _) =>
                            CircularProgressIndicator(
                              value: erased ? 1 : value,
                              strokeWidth: 6,
                              color: Theme.of(context).colorScheme.error,
                              backgroundColor: Theme.of(
                                context,
                              ).colorScheme.error.withValues(alpha: 0.12),
                            ),
                      ),
                      Center(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          child: erased
                              ? CheckCircleBoldDuotoneIcon(
                                  key: const ValueKey('done'),
                                  size: 56,
                                  color: Theme.of(context).colorScheme.error,
                                )
                              : erasing
                              ? TrashBinTrashBoldDuotoneIcon(
                                  key: const ValueKey('busy'),
                                  size: 56,
                                  color: Theme.of(context).colorScheme.error,
                                )
                              : Text(
                                  '${left.clamp(1, Panic.grace)}',
                                  key: ValueKey(left),
                                  style: Theme.of(context)
                                      .textTheme
                                      .displayMedium
                                      ?.copyWith(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.error,
                                        fontWeight: FontWeight.w700,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 32),
                Text(
                  erased
                      ? 'Everything is erased'
                      : erasing
                      ? 'Erasing…'
                      : 'Erasing everything',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Every identity, message, attachment and key on this phone will be destroyed. This cannot be undone.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                AnimatedOpacity(
                  opacity: erasing ? 0 : 1,
                  duration: const Duration(milliseconds: 200),
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    onPressed: erasing
                        ? null
                        : () {
                            ticker?.cancel();
                            Navigator.of(context).maybePop();
                          },
                    child: const Text('Cancel'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
