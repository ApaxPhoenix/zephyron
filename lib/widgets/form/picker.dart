import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/linear/alt_arrow_down.dart';
import 'package:flutter_solar_icons/linear/check.dart';
import 'package:flutter_solar_icons/linear/sort_vertical.dart';
import 'package:zephyron/app/theme.dart';

class Picker<T> extends StatelessWidget {
  final T? value;
  final List<(T, String)> options;
  final ValueChanged<T>? pick;
  final Widget Function(T option)? leading;
  final String? hint;

  const Picker({
    super.key,
    required this.value,
    required this.options,
    required this.pick,
    this.leading,
    this.hint,
  });

  @override
  Widget build(BuildContext context) {
    final label = options
        .where((option) => option.$1 == value)
        .map((option) => option.$2)
        .firstOrNull;
    return LayoutBuilder(
      builder: (context, box) => PopupMenuButton<T>(
        enabled: pick != null,
        tooltip: '',
        position: PopupMenuPosition.under,
        offset: const Offset(0, 6),
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(Palette.corner),
        constraints: hint == null
            ? const BoxConstraints(minWidth: 200, maxWidth: 300)
            : BoxConstraints(
                minWidth: box.maxWidth,
                maxWidth: box.maxWidth,
                maxHeight: 320,
              ),
        onSelected: pick,
        itemBuilder: (context) => [
          for (final (option, text) in options)
            PopupMenuItem<T>(
              value: option,
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Semantics(
                selected: option == value,
                child: Container(
                  height: 46,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: option == value
                        ? Theme.of(context).colorScheme.primaryContainer
                        : null,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      if (leading != null) ...[
                        leading!(option),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Text(
                          text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyLarge
                              ?.copyWith(
                                fontSize: 15,
                                fontWeight: option == value
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: option == value
                                    ? Theme.of(
                                        context,
                                      ).colorScheme.onPrimaryContainer
                                    : null,
                              ),
                        ),
                      ),
                      if (option == value) ...[
                        const SizedBox(width: 12),
                        CheckLinearIcon(
                          size: 20,
                          color: Theme.of(
                            context,
                          ).colorScheme.onPrimaryContainer,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
        child: hint == null
            ? Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 12,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label ?? '',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 6),
                    SortVerticalLinearIcon(
                      size: 18,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              )
            : Container(
                constraints: const BoxConstraints(minHeight: 54),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(Palette.corner),
                ),
                child: Row(
                  children: [
                    if (leading != null && label != null) ...[
                      leading!(value as T),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Text(
                        label ?? hint!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          fontSize: 15,
                          color: label == null
                              ? Theme.of(context).colorScheme.onSurfaceVariant
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    AltArrowDownLinearIcon(
                      size: 20,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
