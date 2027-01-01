import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/linear/alt_arrow_right.dart';

class Plate extends StatelessWidget {
  final Widget face;
  final String name;
  final String caption;

  final bool live;
  final VoidCallback? open;

  const Plate({
    super.key,
    required this.face,
    required this.name,
    required this.caption,
    this.live = false,
    this.open,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainer,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: open,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(5.0, 5.0, 10.0, 5.0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                face,
                const SizedBox(width: 9.0),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontSize: 15.0,
                          height: 1.2,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.centerLeft,
                          children: [...previous, ?current],
                        ),
                        child: Text(
                          caption,
                          key: ValueKey(caption),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                fontSize: 11.5,
                                height: 1.25,
                                color: live
                                    ? Theme.of(context).colorScheme.primary
                                    : null,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (open != null) ...[
                  const SizedBox(width: 2.0),
                  AltArrowRightLinearIcon(
                    size: 18.0,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
