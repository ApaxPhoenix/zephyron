import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/eye.dart';
import 'package:flutter_solar_icons/bold_duotone/eye_closed.dart';
import 'package:flutter_solar_icons/bold_duotone/stopwatch.dart';
import 'package:flutter_solar_icons/linear/infinite.dart';
import 'package:zephyron/models/chat/enums.dart';
import 'package:zephyron/models/person/enums.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/widgets/person/avatar.dart';
import 'package:zephyron/widgets/frame/section.dart';
import 'package:zephyron/widgets/frame/sign.dart';

class Command {
  final Widget icon;
  final String label;
  final bool destructive;
  final VoidCallback run;

  const Command({
    required this.icon,
    required this.label,
    required this.run,
    this.destructive = false,
  });
}

class Sheets {
  static Widget handle(BuildContext context) {
    return Container(
      width: 36,
      height: 4,
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(3),
      ),
    );
  }

  static Future<void> actions(
    BuildContext context, {
    Widget? header,
    required List<Command> items,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: false,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                handle(sheet),
                if (header != null) ...[header, const SizedBox(height: 12)],
                Group(
                  children: [
                    for (final item in items)
                      ListTile(
                        leading: Sign(
                          item.icon,
                          color: item.destructive
                              ? Theme.of(sheet).colorScheme.error
                              : null,
                        ),
                        title: Text(
                          item.label,
                          style: item.destructive
                              ? TextStyle(
                                  color: Theme.of(sheet).colorScheme.error,
                                )
                              : null,
                        ),
                        minTileHeight: 52,
                        onTap: () {
                          Navigator.pop(sheet);
                          item.run();
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  static Future<bool> confirm(
    BuildContext context, {
    required String title,
    required String message,
    String action = 'Delete',
  }) async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      builder: (sheet) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                handle(sheet),
                const SizedBox(height: 4),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Theme.of(sheet).colorScheme.onSurface,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Theme.of(sheet).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(sheet, false),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Theme.of(sheet).colorScheme.error,
                          foregroundColor: Theme.of(sheet).colorScheme.onError,
                        ),
                        onPressed: () => Navigator.pop(sheet, true),
                        child: Text(action),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    return result ?? false;
  }

  static Future<String?> passphrase(
    BuildContext context, {
    required String title,
    required String message,
    required Future<bool> Function(String input) check,
    String action = 'Continue',
  }) {
    return showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => Passphrase(
        title: title,
        message: message,
        action: action,
        check: check,
      ),
    );
  }

  static Future<T?> pick<T>(
    BuildContext context, {
    required String title,
    required String subtitle,
    required T current,
    required List<Choice<T>> options,
    int? split,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: handle(sheet)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    style: Theme.of(sheet).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
                  child: Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: Theme.of(
                      sheet,
                    ).textTheme.bodySmall?.copyWith(fontSize: 13),
                  ),
                ),
                for (var index = 0; index < options.length; index++) ...[
                  if (index > 0 && index == split) const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Material(
                      color: Theme.of(context).colorScheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(Palette.corner),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: options[index].key,
                        onTap: () => Navigator.pop(sheet, options[index].value),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 28,
                                child: Center(child: options[index].leading),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      options[index].label,
                                      style: Theme.of(sheet)
                                          .textTheme
                                          .titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                    if (options[index].hint != null) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        options[index].hint!,
                                        style: Theme.of(
                                          sheet,
                                        ).textTheme.bodySmall,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Icon(
                                options[index].value == current
                                    ? Icons.radio_button_checked_rounded
                                    : Icons.radio_button_unchecked_rounded,
                                size: 22,
                                color: options[index].value == current
                                    ? Theme.of(context).colorScheme.primary
                                    : Theme.of(context).colorScheme.outline,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  static Future<Availability?> availability(
    BuildContext context, {
    required Availability current,
  }) {
    return pick(
      context,
      title: 'Set Status',
      subtitle: 'Choose how you show up to your trustees.',
      current: current,
      split: 1,
      options: [
        for (final state in Availability.values)
          Choice(
            value: state,
            label: state.label,
            hint: state.hint,
            leading: Glyph(availability: state, size: 20),
            key: ValueKey('status:${state.name}'),
          ),
      ],
    );
  }

  static Future<Fuse?> fuse(BuildContext context, {required Fuse current}) {
    return pick(
      context,
      title: 'Disappearing Messages',
      subtitle:
          'New messages in this chat are deleted from both phones once the timer runs out. Your trustee sees the change.',
      current: current,
      split: 1,
      options: [
        for (final chosen in Fuse.values)
          Choice(
            value: chosen,
            label: chosen.label,
            hint: chosen == Fuse.off
                ? 'Keep messages until you delete them'
                : null,
            leading: Sign(
              chosen == Fuse.off
                  ? const InfiniteLinearIcon()
                  : const StopwatchBoldDuotoneIcon(),
              size: 20,
              color: chosen == Fuse.off
                  ? Theme.of(context).colorScheme.onSurfaceVariant
                  : Theme.of(context).colorScheme.primary,
            ),
            key: ValueKey('fuse:${chosen.name}'),
          ),
      ],
    );
  }
}

class Choice<T> {
  final T value;
  final String label;
  final String? hint;
  final Widget leading;
  final Key? key;

  const Choice({
    required this.value,
    required this.label,
    required this.leading,
    this.hint,
    this.key,
  });
}

class Passphrase extends StatefulWidget {
  final String title;
  final String message;
  final String action;
  final Future<bool> Function(String input) check;

  const Passphrase({
    super.key,
    required this.title,
    required this.message,
    required this.action,
    required this.check,
  });

  @override
  State<Passphrase> createState() => _Passphrase();
}

class _Passphrase extends State<Passphrase> {
  final TextEditingController field = TextEditingController();
  bool hidden = true;
  bool busy = false;
  String? error;

  Future<void> send() async {
    final input = field.text;
    if (input.isEmpty) {
      setState(() => error = 'Enter your passphrase');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    final navigator = Navigator.of(context);
    final right = await widget.check(input);
    if (!mounted) return;
    if (right) {
      navigator.pop(input);
      return;
    }
    setState(() {
      busy = false;
      error = 'That is not this identity\'s passphrase';
    });
  }

  @override
  void dispose() {
    field.clear();
    field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          12,
          24,
          20 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Sheets.handle(context),
            const SizedBox(height: 4),
            Text(
              widget.title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              widget.message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: field,
              obscureText: hidden,
              autofocus: true,
              enabled: !busy,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => send(),
              onChanged: (_) {
                if (error != null) setState(() => error = null);
              },
              decoration: InputDecoration(
                hintText: 'Your passphrase',
                errorText: error,
                errorMaxLines: 3,
                suffixIcon: IconButton(
                  tooltip: hidden ? 'Show' : 'Hide',
                  icon: Sign(
                    hidden
                        ? const EyeBoldDuotoneIcon()
                        : const EyeClosedBoldDuotoneIcon(),
                  ),
                  onPressed: () => setState(() => hidden = !hidden),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed: busy ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed: busy ? null : send,
                    child: busy
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(widget.action),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
