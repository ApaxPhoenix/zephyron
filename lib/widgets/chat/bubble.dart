import 'package:flutter/material.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/widgets/frame/sign.dart';

class Bubble {
  static const double curve = 20;

  static const double shared = 6;

  static const EdgeInsets padding = EdgeInsets.fromLTRB(14, 9, 14, 9);

  static const double size = 15.5;

  static Color ink(ColorScheme scheme, {required bool mine}) =>
      mine ? Palette.white : scheme.onSurface;

  static TextStyle text(ColorScheme scheme, {required bool mine}) => TextStyle(
    color: ink(scheme, mine: mine),
    fontSize: size,
    height: 1.35,
  );

  static BorderRadius corners({
    required bool mine,
    required bool above,
    required bool below,
  }) {
    const round = Radius.circular(curve);
    const small = Radius.circular(shared);
    return BorderRadius.only(
      topLeft: !mine && above ? small : round,
      bottomLeft: !mine && below ? small : round,
      topRight: mine && above ? small : round,
      bottomRight: mine && below ? small : round,
    );
  }

  static BoxDecoration style(
    ColorScheme scheme, {
    required bool mine,
    bool above = false,
    bool below = false,
  }) => BoxDecoration(
    color: mine ? Palette.blue : scheme.surfaceContainer,
    borderRadius: corners(mine: mine, above: above, below: below),
  );

  static bool large(String text) {
    final trimmed = text.trim();
    return trimmed.isNotEmpty &&
        trimmed.characters.length <= 3 &&
        _emoji.hasMatch(trimmed);
  }

  static final RegExp _emoji = RegExp(
    r'^[\p{Extended_Pictographic}\p{Emoji_Modifier}\p{Regional_Indicator}\u200d\ufe0f]+$',
    unicode: true,
  );
}

class Wash extends StatelessWidget {
  final bool mine;
  final BorderRadius radius;
  final Widget child;

  const Wash({
    super.key,
    required this.mine,
    this.radius = BorderRadius.zero,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (!mine) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainer,
          borderRadius: radius,
        ),
        child: child,
      );
    }
    return CustomPaint(
      painter: _Tide(
        own: context,
        list: Scrollable.maybeOf(context),
        radius: radius,
      ),
      child: child,
    );
  }
}

class _Tide extends CustomPainter {
  final BuildContext own;
  final ScrollableState? list;
  final BorderRadius radius;

  _Tide({required this.own, required this.list, required this.radius})
    : super(repaint: list?.position);

  @override
  void paint(Canvas canvas, Size size) {
    final box = own.findRenderObject() as RenderBox?;
    final view = list?.context.findRenderObject() as RenderBox?;
    var whole = Offset.zero & size;
    if (box != null && box.attached && view != null && view.hasSize) {
      whole = -box.localToGlobal(Offset.zero, ancestor: view) & view.size;
    }
    canvas.drawRRect(
      radius.toRRect(Offset.zero & size),
      Paint()..shader = Palette.tide.createShader(whole),
    );
  }

  @override
  bool shouldRepaint(_Tide previous) =>
      previous.list != list || previous.radius != radius;
}

class Slip extends StatelessWidget {
  final String text;
  final Widget? icon;

  const Slip(this.text, {super.key, this.icon});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: icon == null
          ? const EdgeInsets.fromLTRB(24, 22, 24, 6)
          : const EdgeInsets.fromLTRB(40, 16, 40, 2),
      child: Text.rich(
        TextSpan(
          children: [
            if (icon != null) ...[
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Sign(
                  icon!,
                  size: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const TextSpan(text: ' '),
            ],
            TextSpan(text: text),
          ],
        ),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 12,
          height: 1.4,
          fontWeight: icon == null ? FontWeight.w500 : FontWeight.w400,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
