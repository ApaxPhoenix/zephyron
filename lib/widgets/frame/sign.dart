import 'package:flutter/material.dart';

class Sign extends StatelessWidget {
  final Widget icon;
  final double? size;
  final Color? color;

  const Sign(this.icon, {super.key, this.size, this.color});

  @override
  Widget build(BuildContext context) => IconTheme.merge(
    data: IconThemeData(size: size, color: color),
    child: Center(widthFactor: 1, heightFactor: 1, child: icon),
  );
}

class Halo extends StatelessWidget {
  final Widget icon;
  final double size;

  const Halo(this.icon, {super.key, this.size = 21.0});

  @override
  Widget build(BuildContext context) {
    final color = IconTheme.of(context).color;
    return Transform.translate(
      offset: const Offset(8.0, 0.0),
      child: Container(
        width: 40.0,
        height: 40.0,
        decoration: BoxDecoration(
          color: color == Theme.of(context).colorScheme.onSurface
              ? Theme.of(context).colorScheme.surfaceContainer
              : color?.withValues(alpha: 0.11),
          shape: BoxShape.circle,
        ),
        child: Sign(icon, size: size),
      ),
    );
  }
}
