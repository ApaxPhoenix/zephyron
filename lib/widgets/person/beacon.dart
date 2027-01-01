import 'package:flutter/material.dart';
import 'package:zephyron/services/transport/enums.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/native/tor.dart';

class Masthead extends StatelessWidget implements PreferredSizeWidget {
  static const double height = 64;

  final String title;
  final List<Widget> actions;
  final PreferredSizeWidget? bottom;

  const Masthead(this.title, {super.key, this.actions = const [], this.bottom});

  @override
  Size get preferredSize =>
      Size.fromHeight(height + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    return AppBar(
      automaticallyImplyLeading: false,
      toolbarHeight: height,
      title: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 2),
          const Beacon(),
        ],
      ),
      actions: actions,
      bottom: bottom,
    );
  }
}

class Beacon extends StatefulWidget {
  const Beacon({super.key});

  @override
  State<Beacon> createState() => _Beacon();
}

class _Beacon extends State<Beacon> with SingleTickerProviderStateMixin {
  late final AnimationController pulse;

  @override
  void initState() {
    super.initState();
    pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
  }

  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        Courier.instance.reach,
        Sentinel.summon().progress,
      ]),
      builder: (context, _) {
        final reach = Courier.instance.reach.value;
        final progress = Sentinel.summon().progress.value;

        if (reach == Reach.online) {
          if (pulse.isAnimating) pulse.stop();
        } else if (!pulse.isAnimating) {
          pulse.repeat(reverse: true);
        }

        final (Color tone, String text) = switch (reach) {
          Reach.online => (const Color(0xFF2E9E57), 'Connected'),
          Reach.connecting => (
            const Color(0xFFD9922B),
            progress > 0 && progress < 100
                ? 'Connecting $progress%'
                : 'Connecting',
          ),
          Reach.offline => (Theme.of(context).colorScheme.error, 'Offline'),
        };

        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            FadeTransition(
              opacity: reach == Reach.online
                  ? const AlwaysStoppedAnimation(1.0)
                  : Tween(begin: 0.35, end: 1.0).animate(pulse),
              child: Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
              ),
            ),
            const SizedBox(width: 6),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: Text(
                text,
                key: ValueKey(text),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 12,
                  letterSpacing: 0,
                  fontWeight: FontWeight.w400,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
