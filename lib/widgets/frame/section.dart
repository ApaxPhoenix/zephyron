import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/close_circle.dart';
import 'package:flutter_solar_icons/linear/alt_arrow_left.dart';
import 'package:flutter_solar_icons/linear/alt_arrow_right.dart';
import 'package:flutter_solar_icons/linear/magnifier.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/widgets/frame/sign.dart';
import 'package:zephyron/widgets/chat/stamp.dart';

class Tally extends StatelessWidget {
  final int count;

  const Tally({super.key, required this.count});

  @override
  Widget build(BuildContext context) {
    return Text(
      '$count',
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        fontSize: 13,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

class Since extends StatelessWidget {
  final DateTime time;

  const Since({super.key, required this.time});

  @override
  Widget build(BuildContext context) => Text(
    ' · ${brief(time)}',
    maxLines: 1,
    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}

class Heading extends StatelessWidget {
  final String text;
  final int? count;
  final String? description;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  const Heading(
    this.text, {
    super.key,
    this.count,
    this.description,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(4, 24, 4, 8),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        text,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    if (count != null) ...[
                      const SizedBox(width: 6),
                      Tally(count: count!),
                    ],
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          if (description != null) ...[
            const SizedBox(height: 4),
            Text(
              description!,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(fontSize: 13, height: 1.4),
            ),
          ],
        ],
      ),
    );
  }
}

class Seek extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final VoidCallback changed;

  const Seek({
    super.key,
    required this.controller,
    required this.hint,
    required this.changed,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      textInputAction: TextInputAction.search,
      style: Theme.of(context).textTheme.bodyLarge?.copyWith(fontSize: 15),
      decoration: Palette.field(
        context,
        hint,
        prefix: const MagnifierLinearIcon(size: 21),
        suffix: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear',
                icon: const CloseCircleBoldDuotoneIcon(size: 18),
                onPressed: () {
                  controller.clear();
                  changed();
                },
              ),
      ),
      onChanged: (_) => changed(),
    );
  }
}

class Group extends StatelessWidget {
  final List<Widget> children;

  const Group({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}

class Onward extends StatelessWidget {
  const Onward({super.key});

  @override
  Widget build(BuildContext context) => AltArrowRightLinearIcon(
    size: 22,
    color: Theme.of(context).colorScheme.onSurfaceVariant,
  );
}

class Pager extends StatelessWidget {
  final int page;
  final int pages;
  final ValueChanged<int> turn;

  const Pager({
    super.key,
    required this.page,
    required this.pages,
    required this.turn,
  });

  static int count(int total, int size) =>
      total == 0 ? 1 : (total + size - 1) ~/ size;

  static List<T> slice<T>(List<T> items, int page, int size) {
    final start = (page * size).clamp(0, items.length);
    return items.sublist(start, (start + size).clamp(0, items.length));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            tooltip: 'Previous page',
            style: Palette.round(Theme.of(context).colorScheme),
            onPressed: page > 0 ? () => turn(page - 1) : null,
            icon: const AltArrowLeftLinearIcon(size: 20),
          ),
          SizedBox(
            width: 96,
            child: Text(
              'Page ${page + 1} of $pages',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Next page',
            style: Palette.round(Theme.of(context).colorScheme),
            onPressed: page < pages - 1 ? () => turn(page + 1) : null,
            icon: const AltArrowRightLinearIcon(size: 20),
          ),
        ],
      ),
    );
  }
}

class Vacant extends StatelessWidget {
  final Widget icon;
  final String text;

  final String? image;

  const Vacant({super.key, required this.icon, required this.text, this.image});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 32),
      child: Column(
        children: [
          if (image != null)
            Image.asset(
              'assets/images/$image.png',
              height: 150,
              excludeFromSemantics: true,
            )
          else
            Sign(
              icon,
              size: 26,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          SizedBox(height: image != null ? 16 : 10),
          Text(
            text,
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(fontSize: 13, height: 1.4),
          ),
        ],
      ),
    );
  }
}
