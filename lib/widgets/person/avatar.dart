import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold/circle.dart';
import 'package:flutter_solar_icons/bold/minus_circle.dart';
import 'package:flutter_solar_icons/bold/moon.dart';
import 'package:flutter_solar_icons/linear/circle.dart';
import 'package:zephyron/models/person/enums.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/widgets/frame/sign.dart';

(Color, Color) color(BuildContext context, String label) {
  final colors = Theme.of(context).brightness == Brightness.light
      ? const [
          (Color(0xFFDFE9FF), Color(0xFF0A3BB0)),
          (Color(0xFFD9ECF8), Color(0xFF0B4F7A)),
          (Color(0xFFDDEFF0), Color(0xFF0F5560)),
          (Color(0xFFE1E6F5), Color(0xFF2C4486)),
          (Color(0xFFE3E8EE), Color(0xFF3B4858)),
          (Color(0xFFD6E4FA), Color(0xFF123F8C)),
        ]
      : const [
          (Color(0xFF14275A), Color(0xFFB4CAFF)),
          (Color(0xFF123446), Color(0xFFA9D5EF)),
          (Color(0xFF123A3F), Color(0xFFA5DADF)),
          (Color(0xFF212C4D), Color(0xFFBCC9F0)),
          (Color(0xFF2A313C), Color(0xFFC5CFDC)),
          (Color(0xFF172F57), Color(0xFFB0CBF7)),
        ];
  return colors[label.trim().toLowerCase().codeUnits.fold(
        7,
        (total, unit) => (total * 31 + unit) & 0x3fffffff,
      ) %
      colors.length];
}

class Avatar extends StatelessWidget {
  final String label;
  final double size;
  final Uint8List? image;
  final bool? online;
  final Availability availability;

  const Avatar({
    super.key,
    required this.label,
    this.size = 48.0,
    this.image,
    this.online,
    this.availability = Availability.available,
  });

  static Color tone(Availability availability) {
    return switch (availability) {
      Availability.available => const Color(0xFF2E9E57),
      Availability.away => const Color(0xFFD9922B),
      Availability.busy => const Color(0xFFD64545),
      Availability.invisible => const Color(0xFF8E8E93),
    };
  }

  @override
  Widget build(BuildContext context) {
    final words = label
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    final initials = words.isEmpty
        ? '?'
        : words.length == 1
        ? words.first.characters.first.toUpperCase()
        : (words[0].characters.first + words[1].characters.first).toUpperCase();

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: Container(
              key: ValueKey(image?.length ?? initials),
              width: size,
              height: size,
              alignment: Alignment.center,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: image != null
                    ? Theme.of(context).colorScheme.surfaceContainerHigh
                    : color(context, label).$1,
              ),
              child: image != null
                  ? Image.memory(
                      image!,
                      width: size,
                      height: size,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      cacheWidth:
                          (size * MediaQuery.devicePixelRatioOf(context))
                              .round(),
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    )
                  : Text(
                      initials,
                      style: TextStyle(
                        color: color(context, label).$2,
                        fontWeight: FontWeight.w600,
                        fontSize: size * 0.35,
                        letterSpacing: 0.2,
                      ),
                    ),
            ),
          ),
          if (online != null)
            Positioned(
              right: -1,
              bottom: -1,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                width: size * 0.28,
                height: size * 0.28,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: online!
                      ? Avatar.tone(availability)
                      : Theme.of(context).colorScheme.outline,
                  border: Border.all(
                    color: Theme.of(context).colorScheme.surface,
                    width: size * 0.05,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class Portrait extends StatelessWidget {
  final String address;
  final double size;
  final bool presence;

  const Portrait({
    super.key,
    required this.address,
    this.size = 48.0,
    this.presence = true,
  });

  @override
  Widget build(BuildContext context) {
    final trustee = Courier.instance.roster[address];
    return Avatar(
      label: trustee?.label ?? address,
      size: size,
      image: trustee?.avatar,
      availability: trustee?.availability ?? Availability.available,
      online: presence && Courier.instance.online(address) ? true : null,
    );
  }
}

class Glyph extends StatelessWidget {
  final Availability availability;
  final double size;

  const Glyph({super.key, required this.availability, this.size = 18});

  @override
  Widget build(BuildContext context) {
    return Sign(
      switch (availability) {
        Availability.available => const CircleBoldIcon(),
        Availability.away => const MoonBoldIcon(),
        Availability.busy => const MinusCircleBoldIcon(),
        Availability.invisible => const CircleLinearIcon(),
      },
      size: size,
      color: Avatar.tone(availability),
    );
  }
}

class Cover extends StatelessWidget {
  final Uint8List? banner;
  final double height;
  final BorderRadius radius;

  const Cover({
    super.key,
    required this.banner,
    this.height = 120,
    this.radius = BorderRadius.zero,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: radius,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          layoutBuilder: (current, previous) =>
              Stack(fit: StackFit.expand, children: [...previous, ?current]),
          child: banner != null
              ? Image.memory(
                  banner!,
                  key: ValueKey(banner!.length),
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                )
              : DecoratedBox(
                  key: const ValueKey('plain'),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  ),
                ),
        ),
      ),
    );
  }
}

class Figure extends StatelessWidget {
  final Uint8List? banner;
  final Widget child;

  final double size;

  final double curve;

  final AlignmentGeometry alignment;

  const Figure({
    super.key,
    required this.banner,
    required this.child,
    required this.size,
    this.curve = 999,
    this.alignment = Alignment.bottomCenter,
  });

  static const double height = 116;
  static const double gap = 4;

  @override
  Widget build(BuildContext context) {
    const side = EdgeInsets.symmetric(horizontal: 16);
    if (banner == null) {
      return Padding(
        padding: side.copyWith(top: 16),
        child: Align(alignment: alignment, heightFactor: 1, child: child),
      );
    }
    return SizedBox(
      height: height + size / 2 + gap,
      child: Stack(
        alignment: alignment,
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: Cover(banner: banner, height: height),
          ),
          Padding(
            padding: side,
            child: Container(
              padding: const EdgeInsets.all(gap),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(curve),
              ),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

class Crest extends StatelessWidget {
  final String label;
  final Uint8List? image;
  final double size;

  const Crest({super.key, required this.label, this.image, this.size = 48});

  @override
  Widget build(BuildContext context) {
    final words = label
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    final initials = words.isEmpty
        ? '?'
        : words
              .take(2)
              .map((word) => word.characters.first.toUpperCase())
              .join();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: image != null
            ? Theme.of(context).colorScheme.surfaceContainerHigh
            : color(context, label).$1,
        borderRadius: BorderRadius.circular(size * 0.24),
      ),
      child: image != null
          ? Image.memory(
              image!,
              width: size,
              height: size,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            )
          : Text(
              initials,
              style: TextStyle(
                color: color(context, label).$2,
                fontWeight: FontWeight.w600,
                fontSize: size * 0.34,
                letterSpacing: 0.2,
              ),
            ),
    );
  }
}
