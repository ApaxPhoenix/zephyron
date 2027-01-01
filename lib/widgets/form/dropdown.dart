import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/map_point.dart';
import 'package:zephyron/models/place/location.dart';

class Dropdown extends StatefulWidget {
  final TextEditingController controller;
  final Future<List<Location>> Function(String query) search;
  final void Function(Location selected) select;
  final InputDecoration decoration;
  final Location? selected;

  final String? empty;

  final FocusNode? focus;

  const Dropdown({
    super.key,
    required this.controller,
    required this.search,
    required this.select,
    this.decoration = const InputDecoration(),
    this.selected,
    this.empty,
    this.focus,
  });

  @override
  State<Dropdown> createState() => _Dropdown();
}

class _Dropdown extends State<Dropdown> with SingleTickerProviderStateMixin {
  final link = LayerLink();
  late final FocusNode focus = widget.focus ?? FocusNode();

  OverlayEntry? entry;
  List<Location> items = [];
  bool active = false;
  Timer? timer;

  late final AnimationController controller;
  late final Animation<double> fade;
  late final Animation<Offset> slide;

  @override
  void initState() {
    super.initState();
    controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );

    fade = CurvedAnimation(parent: controller, curve: Curves.easeOut);

    slide = Tween<Offset>(
      begin: const Offset(0.0, -0.05),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: controller, curve: Curves.easeOutCubic));

    focus.addListener(fold);
  }

  void fold() {
    if (focus.hasFocus) return;
    entry?.remove();
    entry = null;
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: link,
      child: TextFormField(
        controller: widget.controller,
        focusNode: focus,
        onChanged: (String query) {
          if (timer?.isActive ?? false) timer!.cancel();

          if (query.trim().isEmpty) {
            setState(() => items = []);
            entry?.remove();
            entry = null;
            return;
          }

          timer = Timer(const Duration(milliseconds: 250), () async {
            setState(() => active = true);
            try {
              final data = await widget.search(query);
              if (mounted) {
                setState(() {
                  items = data;
                  active = false;
                });
                if ((items.isNotEmpty || widget.empty != null) &&
                    focus.hasFocus) {
                  if (entry != null) {
                    entry!.markNeedsBuild();
                    controller.forward(from: 0.0);
                  } else {
                    final box = this.context.findRenderObject() as RenderBox?;
                    if (box != null && box.attached) {
                      final size = box.size;
                      entry = OverlayEntry(
                        builder: (context) {
                          return Stack(
                            children: [
                              Positioned.fill(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  onTap: () {
                                    focus.unfocus();
                                    entry?.remove();
                                    entry = null;
                                  },
                                ),
                              ),
                              Positioned(
                                width: size.width,
                                child: CompositedTransformFollower(
                                  link: link,
                                  showWhenUnlinked: false,
                                  offset: Offset(0.0, size.height + 8.0),
                                  child: FadeTransition(
                                    opacity: fade,
                                    child: SlideTransition(
                                      position: slide,
                                      child: Material(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.surface,
                                        borderRadius: BorderRadius.circular(20),
                                        clipBehavior: Clip.antiAlias,
                                        child: Container(
                                          constraints: const BoxConstraints(
                                            maxHeight: 300,
                                          ),
                                          child: ListView.builder(
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 4,
                                            ),
                                            shrinkWrap: true,
                                            itemCount: math.max(
                                              items.length,
                                              1,
                                            ),
                                            itemBuilder: (context, index) {
                                              if (items.isEmpty) {
                                                return Padding(
                                                  padding: const EdgeInsets.all(
                                                    16,
                                                  ),
                                                  child: Text(
                                                    widget.empty ?? '',
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .bodyMedium
                                                        ?.copyWith(
                                                          color: Theme.of(context)
                                                              .colorScheme
                                                              .onSurfaceVariant,
                                                        ),
                                                  ),
                                                );
                                              }
                                              final location = items[index];
                                              final name =
                                                  location.ascii.isNotEmpty
                                                  ? location.ascii
                                                  : 'Unknown Location';
                                              final isSelected =
                                                  widget.selected?.id ==
                                                  location.id;

                                              return Semantics(
                                                button: true,
                                                selected: isSelected,
                                                child: InkWell(
                                                  overlayColor:
                                                      const WidgetStatePropertyAll(
                                                        Colors.transparent,
                                                      ),
                                                  onTap: () {
                                                    widget.controller.text =
                                                        name;
                                                    widget.select(location);
                                                    focus.unfocus();
                                                    entry?.remove();
                                                    entry = null;
                                                  },
                                                  child: Padding(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 16,
                                                          vertical: 12,
                                                        ),
                                                    child: Row(
                                                      children: [
                                                        MapPointBoldDuotoneIcon(
                                                          size: 20,
                                                          color: Theme.of(context)
                                                              .colorScheme
                                                              .onSurfaceVariant,
                                                        ),
                                                        const SizedBox(
                                                          width: 12,
                                                        ),
                                                        Expanded(
                                                          child: Column(
                                                            crossAxisAlignment:
                                                                CrossAxisAlignment
                                                                    .start,
                                                            children: [
                                                              Text(
                                                                name,
                                                                style: Theme.of(context)
                                                                    .textTheme
                                                                    .bodyMedium
                                                                    ?.copyWith(
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .w600,
                                                                    ),
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis,
                                                              ),
                                                              const SizedBox(
                                                                height: 2,
                                                              ),
                                                              Text(
                                                                '${location.latitude.toStringAsFixed(4)}, ${location.longitude.toStringAsFixed(4)}',
                                                                style: Theme.of(context)
                                                                    .textTheme
                                                                    .bodySmall
                                                                    ?.copyWith(
                                                                      color: Theme.of(
                                                                        context,
                                                                      ).colorScheme.onSurfaceVariant,
                                                                    ),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          width: 12,
                                                        ),
                                                        Icon(
                                                          isSelected
                                                              ? Icons
                                                                    .radio_button_checked_rounded
                                                              : Icons
                                                                    .radio_button_unchecked_rounded,
                                                          size: 22,
                                                          color: isSelected
                                                              ? Theme.of(
                                                                      context,
                                                                    )
                                                                    .colorScheme
                                                                    .primary
                                                              : Theme.of(
                                                                      context,
                                                                    )
                                                                    .colorScheme
                                                                    .outline,
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      );
                      Overlay.of(this.context).insert(entry!);
                      controller.forward(from: 0.0);
                    }
                  }
                } else {
                  entry?.remove();
                  entry = null;
                }
              }
            } catch (error) {
              developer.log(
                'Error updating search dropdown: $error',
                error: error,
                stackTrace: StackTrace.current,
                level: 1000,
                name: 'Dropdown.update',
              );
              if (mounted) {
                setState(() => active = false);
              }
            }
          });
        },
        decoration: widget.decoration.copyWith(
          suffixIcon: active
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: Padding(
                    padding: EdgeInsets.all(14.0),
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : widget.decoration.suffixIcon,
        ),
      ),
    );
  }

  @override
  void dispose() {
    try {
      timer?.cancel();
      controller.dispose();
      focus.removeListener(fold);
      if (widget.focus == null) focus.dispose();
      entry?.remove();
      entry = null;
    } catch (error) {
      developer.log(
        'Cleanup error in dropdown field dispose: $error',
        error: error,
        stackTrace: StackTrace.current,
        level: 1000,
        name: 'Dropdown.dispose',
      );
    }
    super.dispose();
  }
}
