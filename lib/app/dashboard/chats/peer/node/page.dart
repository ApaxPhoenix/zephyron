import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/archive.dart';
import 'package:flutter_solar_icons/bold_duotone/broom.dart';
import 'package:flutter_solar_icons/bold_duotone/calendar.dart';
import 'package:flutter_solar_icons/bold_duotone/chat_round_dots.dart';
import 'package:flutter_solar_icons/bold_duotone/chat_round_line.dart';
import 'package:flutter_solar_icons/bold_duotone/copy.dart';
import 'package:flutter_solar_icons/bold_duotone/export.dart';
import 'package:flutter_solar_icons/bold_duotone/forbidden_circle.dart';
import 'package:flutter_solar_icons/bold_duotone/key_minimalistic_2.dart';
import 'package:flutter_solar_icons/bold_duotone/lock_keyhole_minimalistic.dart';
import 'package:flutter_solar_icons/bold_duotone/lock_keyhole_minimalistic_unlocked.dart';
import 'package:flutter_solar_icons/bold_duotone/pen_2.dart';
import 'package:flutter_solar_icons/bold_duotone/phone_rounded.dart';
import 'package:flutter_solar_icons/bold_duotone/pin.dart';
import 'package:flutter_solar_icons/bold_duotone/qr_code.dart';
import 'package:flutter_solar_icons/bold_duotone/question_circle.dart';
import 'package:flutter_solar_icons/bold_duotone/refresh.dart';
import 'package:flutter_solar_icons/bold_duotone/share.dart';
import 'package:flutter_solar_icons/bold_duotone/shield_check.dart';
import 'package:flutter_solar_icons/bold_duotone/shield_keyhole.dart';
import 'package:flutter_solar_icons/bold_duotone/shield_minus.dart';
import 'package:flutter_solar_icons/bold_duotone/shield_plus.dart';
import 'package:flutter_solar_icons/bold_duotone/speedometer_middle.dart';
import 'package:flutter_solar_icons/bold_duotone/stopwatch.dart';
import 'package:flutter_solar_icons/bold_duotone/user_minus_rounded.dart';
import 'package:flutter_solar_icons/bold_duotone/verified_check.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/app/dashboard/chats/peer/attach.dart';
import 'package:zephyron/models/chat/enums.dart';
import 'package:zephyron/models/person/enums.dart';
import 'package:zephyron/models/person/trustee.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/security/ratchet.dart';
import 'package:zephyron/widgets/person/avatar.dart';
import 'package:zephyron/widgets/person/discovery.dart';
import 'package:zephyron/widgets/frame/section.dart';
import 'package:zephyron/widgets/frame/sheet.dart';
import 'package:zephyron/widgets/frame/sign.dart';
import 'package:zephyron/widgets/chat/stamp.dart';

class Node extends StatefulWidget {
  final String? id;
  final String? name;

  const Node({super.key, this.id, this.name});

  @override
  State<Node> createState() => _Node();
}

class _Node extends State<Node> {
  bool busy = false;

  String get address => widget.id ?? '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (Courier.instance.roster[address]?.trusted == true) ping();
    });
  }

  Future<void> ping() async {
    if (busy || address.isEmpty) return;
    setState(() => busy = true);
    await Courier.instance.ping(address);
    if (mounted) setState(() => busy = false);
  }

  Future<void> trust(Trustee trustee, Trust level) async {
    if (level == Trust.blocked) {
      final sure = await Sheets.confirm(
        context,
        title: 'Block ${trustee.label}?',
        message:
            'Their messages, files and pings are dropped and they stop seeing your profile.',
        action: 'Block',
      );
      if (!sure) return;
    }
    await Courier.instance.trust(trustee.address, level);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Courier.instance,
      builder: (context, _) {
        final trustee = Courier.instance.roster[address];
        if (trustee == null) {
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: Text(
                'This peer was removed.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          );
        }

        final presence = Courier.instance.status(address);
        final online = Courier.instance.online(address);
        final count = Courier.instance.threads[address]?.length ?? 0;
        final mine = Courier.instance.self?.address;
        final code = mine == null ? null : Courier.safety(mine, address);
        final state = trustee.blocked
            ? 'Blocked'
            : online
            ? trustee.availability.label
            : presence.seen != null &&
                  trustee.availability != Availability.invisible
            ? 'Last seen ${ago(presence.seen!)}'
            : busy
            ? 'Reaching out over Tor…'
            : 'Offline';
        return Scaffold(
          appBar: AppBar(
            actions: [
              IconButton(
                tooltip: 'Edit Nickname',
                style: Palette.round(Theme.of(context).colorScheme),
                icon: const Pen2BoldDuotoneIcon(),
                onPressed: () async {
                  final field = TextEditingController(text: trustee.nickname);
                  final result = await showDialog<String>(
                    context: context,
                    builder: (dialog) => AlertDialog(
                      title: const Text('Nickname'),
                      content: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            controller: field,
                            autofocus: true,
                            maxLength: 32,
                            textCapitalization: TextCapitalization.words,
                            decoration: InputDecoration(
                              hintText: trustee.alias.isEmpty
                                  ? 'Name'
                                  : trustee.alias,
                            ),
                            onSubmitted: (value) =>
                                Navigator.pop(dialog, value),
                          ),
                          const Text(
                            'Only visible on this device. Leave empty to use the name they chose.',
                          ),
                        ],
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialog),
                          child: const Text('Cancel'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(dialog, field.text),
                          child: const Text('Save'),
                        ),
                      ],
                    ),
                  );
                  field.dispose();
                  if (result == null) return;
                  await Courier.instance.amend(
                    trustee..nickname = result.trim(),
                  );
                },
              ),
            ],
          ),
          body: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              24 + MediaQuery.paddingOf(context).bottom,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Figure(
                  banner: trustee.banner,
                  size: 96,
                  child: Hero(
                    tag: 'avatar:$address',
                    child: Portrait(address: address, size: 96),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  trustee.label,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                if (trustee.nickname.isNotEmpty && trustee.alias.isNotEmpty)
                  Text(
                    'Calls themselves ${trustee.alias}',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                const SizedBox(height: 2),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    state,
                    key: ValueKey(state),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: Column(
                    children: [
                      if (trustee.mood.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          trustee.mood,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
                      if (trustee.biography.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(trustee.biography, textAlign: TextAlign.center),
                      ],
                    ],
                  ),
                ),
                if (!trustee.blocked) ...[
                  const SizedBox(height: 20),
                  Row(
                    spacing: 8,
                    children: [
                      Deed(
                        icon: const ChatRoundDotsBoldDuotoneIcon(),
                        label: 'Message',
                        run: () {
                          final navigator = Navigator.of(context);
                          var match = false;
                          navigator.popUntil((route) {
                            final arguments = route.settings.arguments;
                            if (route.settings.name ==
                                    '/dashboard/chats/peer' &&
                                arguments is Map &&
                                arguments['peer'] == trustee.address) {
                              match = true;
                              return true;
                            }
                            return route.isFirst;
                          });
                          if (!match) {
                            navigator.pushNamed(
                              '/dashboard/chats/peer',
                              arguments: {'peer': trustee.address},
                            );
                          }
                        },
                      ),
                      if (trustee.trusted)
                        Deed(
                          icon: const PhoneRoundedBoldDuotoneIcon(),
                          label: 'Call',
                          run: () => Navigator.pushNamed(
                            context,
                            '/dashboard/chats/peer/call',
                            arguments: {'peer': address},
                          ),
                        ),
                      Deed(
                        icon: const ExportBoldDuotoneIcon(),
                        label: 'Share',
                        run: () => Sheets.actions(
                          context,
                          items: [
                            Command(
                              icon: const ChatRoundLineBoldDuotoneIcon(),
                              label: 'Send to a Trustee',
                              run: () async {
                                final target = await Chooser.show(
                                  context,
                                  title: 'Send ${trustee.label} to',
                                  exclude: {trustee.address},
                                );
                                if (target == null) return;
                                await Courier.instance.share(
                                  target.address,
                                  trustee,
                                );
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Shared with ${target.label}',
                                    ),
                                  ),
                                );
                              },
                            ),
                            Command(
                              icon: const QrCodeBoldDuotoneIcon(),
                              label: 'Show QR Code',
                              run: () => Discovery.show(
                                context,
                                address: trustee.address,
                                name: trustee.label,
                              ),
                            ),
                            Command(
                              icon: const ShareBoldDuotoneIcon(),
                              label: 'Share Outside Zephyron',
                              run: () => Discovery.spread(
                                trustee.address,
                                trustee.label,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Deed(
                        icon: const RefreshBoldDuotoneIcon(),
                        label: 'Ping',
                        busy: busy,
                        run: ping,
                      ),
                    ],
                  ),
                ],
                const Heading('Chat'),
                Group(
                  children: [
                    ListTile(
                      leading: const StopwatchBoldDuotoneIcon(),
                      title: const Text('Disappearing Messages'),
                      subtitle: Text(
                        trustee.fuse > 0
                            ? 'New messages are deleted after ${Fuse.of(trustee.fuse).label}'
                            : 'Off. Messages stay until you delete them',
                      ),
                      trailing: const Onward(),
                      onTap: trustee.blocked
                          ? null
                          : () async {
                              final chosen = await Sheets.fuse(
                                context,
                                current: Fuse.of(trustee.fuse),
                              );
                              if (chosen != null) {
                                await Courier.instance.fuse(
                                  address,
                                  chosen.seconds,
                                );
                              }
                            },
                    ),
                    SwitchListTile(
                      secondary: const PinBoldDuotoneIcon(),
                      title: const Text('Pinned'),
                      value: trustee.pinned,
                      onChanged: (value) =>
                          Courier.instance.amend(trustee..pinned = value),
                    ),
                    SwitchListTile(
                      secondary: const ArchiveBoldDuotoneIcon(),
                      title: const Text('Archived'),
                      value: trustee.archived,
                      onChanged: (value) =>
                          Courier.instance.amend(trustee..archived = value),
                    ),
                  ],
                ),
                const Heading('Privacy & Security'),
                Group(
                  children: [
                    ListTile(
                      leading: Sign(
                        switch (trustee.trust) {
                          Trust.trustee => const VerifiedCheckBoldDuotoneIcon(),
                          Trust.stranger =>
                            const QuestionCircleBoldDuotoneIcon(),
                          Trust.blocked =>
                            const ForbiddenCircleBoldDuotoneIcon(),
                        },
                        color: trustee.blocked
                            ? Theme.of(context).colorScheme.error
                            : null,
                      ),
                      title: Text(trustee.trust.label),
                      subtitle: Text(switch (trustee.trust) {
                        Trust.trustee =>
                          'Can message you and sees your profile and status',
                        Trust.stranger =>
                          'Messaged you first. They cannot see your profile yet',
                        Trust.blocked => 'Everything from them is dropped',
                      }),
                    ),
                    if (code != null)
                      ListTile(
                        leading: const ShieldCheckBoldDuotoneIcon(),
                        title: const Text('Safety Code'),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 4),
                            Text(
                              '${code.take(3).join('  ')}\n${code.skip(3).join('  ')}',
                              style: TextStyle(
                                fontFamily: Palette.mono,
                                fontSize: 16,
                                letterSpacing: 1.5,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Compare with ${trustee.label} in person. Matching codes mean nobody swapped their key.',
                            ),
                          ],
                        ),
                      ),
                    if (mine != null)
                      FutureBuilder<Bond?>(
                        future: Ratchet.session(
                          Courier.instance.self!,
                          address,
                        ),
                        builder: (context, snapshot) {
                          final pair = snapshot.data;
                          return ListTile(
                            leading: Sign(
                              pair?.quantum == true
                                  ? const ShieldKeyholeBoldDuotoneIcon()
                                  : const LockKeyholeMinimalisticBoldDuotoneIcon(),
                            ),
                            title: const Text('Encryption'),
                            subtitle: Text(
                              pair == null
                                  ? 'A session starts with your first message'
                                  : pair.quantum
                                  ? 'Post-quantum: ML-KEM-768 together with X25519, then the Double Ratchet'
                                  : 'X25519 and the Double Ratchet. Post-quantum starts once both phones support it',
                            ),
                          );
                        },
                      ),
                    ListTile(
                      leading: const KeyMinimalistic2BoldDuotoneIcon(),
                      title: const Text('Discovery Key'),
                      subtitle: SelectableText(
                        address,
                        style: const TextStyle(
                          fontFamily: Palette.mono,
                          fontSize: 12,
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'QR Code',
                            icon: const QrCodeBoldDuotoneIcon(size: 20),
                            onPressed: () => Discovery.show(
                              context,
                              address: address,
                              name: trustee.label,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Copy',
                            icon: const CopyBoldDuotoneIcon(size: 20),
                            onPressed: () => Discovery.copy(context, address),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Heading('Connection'),
                Group(
                  children: [
                    ListTile(
                      leading: const SpeedometerMiddleBoldDuotoneIcon(),
                      title: const Text('Latency'),
                      subtitle: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.centerLeft,
                          children: [...previous, ?current],
                        ),
                        child: Text(
                          presence.latency != null
                              ? '${presence.latency}ms'
                              : 'Offline',
                          key: ValueKey(presence.latency),
                        ),
                      ),
                    ),
                    ListTile(
                      leading: const ChatRoundLineBoldDuotoneIcon(),
                      title: const Text('Messages'),
                      subtitle: Text('$count'),
                    ),
                    ListTile(
                      leading: const CalendarBoldDuotoneIcon(),
                      title: const Text('Added'),
                      subtitle: Text(brief(trustee.created)),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Group(
                  children: [
                    if (trustee.trusted)
                      ListTile(
                        leading: const ShieldMinusBoldDuotoneIcon(),
                        title: const Text('Revoke Trust'),
                        onTap: () => trust(trustee, Trust.stranger),
                      )
                    else if (trustee.stranger)
                      ListTile(
                        leading: const ShieldPlusBoldDuotoneIcon(),
                        title: const Text('Add as Trustee'),
                        onTap: () => trust(trustee, Trust.trustee),
                      ),
                    if (trustee.blocked)
                      ListTile(
                        leading:
                            const LockKeyholeMinimalisticUnlockedBoldDuotoneIcon(),
                        title: const Text('Unblock'),
                        onTap: () => trust(trustee, Trust.stranger),
                      )
                    else
                      ListTile(
                        leading: ForbiddenCircleBoldDuotoneIcon(
                          color: Theme.of(context).colorScheme.error,
                        ),
                        title: Text(
                          'Block',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                        onTap: () => trust(trustee, Trust.blocked),
                      ),
                    ListTile(
                      leading: BroomBoldDuotoneIcon(
                        color: Theme.of(context).colorScheme.error,
                      ),
                      title: Text(
                        'Clear History',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                      onTap: () async {
                        final sure = await Sheets.confirm(
                          context,
                          title: 'Clear History?',
                          message:
                              'Every message and attachment with ${trustee.label} will be wiped from this device.',
                          action: 'Clear',
                        );
                        if (sure) await Courier.instance.clear(address);
                      },
                    ),
                    ListTile(
                      leading: UserMinusRoundedBoldDuotoneIcon(
                        color: Theme.of(context).colorScheme.error,
                      ),
                      title: Text(
                        'Delete Trustee',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                      onTap: () async {
                        final sure = await Sheets.confirm(
                          context,
                          title: 'Delete ${trustee.label}?',
                          message:
                              'The trustee, the conversation and every attachment are removed from this device.',
                        );
                        if (!sure) return;
                        await Courier.instance.remove(address);
                        if (context.mounted) {
                          Navigator.of(
                            context,
                          ).popUntil((route) => route.isFirst);
                        }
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
}

class Deed extends StatelessWidget {
  final Widget icon;
  final String label;
  final VoidCallback run;

  final bool busy;

  const Deed({
    super.key,
    required this.icon,
    required this.label,
    required this.run,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(Palette.corner),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: busy ? null : run,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 13),
            child: Column(
              children: [
                SizedBox.square(
                  dimension: 24,
                  child: busy
                      ? const Padding(
                          padding: EdgeInsets.all(3),
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Sign(icon, size: 23),
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.labelMedium,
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
