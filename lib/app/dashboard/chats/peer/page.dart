import 'package:flutter/material.dart';
import 'package:zephyron/app/dashboard/communities/community/invite.dart';
import 'package:zephyron/widgets/form/consent.dart';
import 'package:zephyron/widgets/frame/sign.dart';
import 'package:zephyron/widgets/media/video.dart';
import 'package:zephyron/widgets/media/voice.dart';
import 'package:flutter/services.dart';
import 'package:flutter_solar_icons/bold_duotone/call_cancel_rounded.dart';
import 'package:flutter_solar_icons/bold_duotone/copy.dart';
import 'package:flutter_solar_icons/bold_duotone/download_minimalistic.dart';
import 'package:flutter_solar_icons/bold_duotone/export.dart';
import 'package:flutter_solar_icons/bold_duotone/gallery.dart';
import 'package:flutter_solar_icons/bold_duotone/gallery_x.dart';
import 'package:flutter_solar_icons/bold_duotone/incoming_call_rounded.dart';
import 'package:flutter_solar_icons/bold_duotone/lock_keyhole_minimalistic.dart';
import 'package:flutter_solar_icons/bold_duotone/microphone.dart';
import 'package:flutter_solar_icons/bold_duotone/outgoing_call_rounded.dart';
import 'package:flutter_solar_icons/bold_duotone/phone_rounded.dart';
import 'package:flutter_solar_icons/bold_duotone/plane_2.dart';
import 'package:flutter_solar_icons/bold_duotone/refresh.dart';
import 'package:flutter_solar_icons/bold_duotone/stopwatch.dart';
import 'package:flutter_solar_icons/bold_duotone/trash_bin_minimalistic.dart';
import 'package:flutter_solar_icons/linear/add.dart';
import 'package:flutter_solar_icons/linear/alt_arrow_down.dart';
import 'package:zephyron/app/dashboard/chats/peer/attach.dart';
import 'package:zephyron/app/dashboard/chats/page.dart';
import 'package:zephyron/app/dashboard/chats/peer/viewer.dart';
import 'package:zephyron/models/chat/enums.dart';
import 'package:zephyron/models/person/enums.dart';
import 'package:zephyron/services/transport/enums.dart';
import 'package:zephyron/models/chat/message.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/security/locker.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/widgets/person/avatar.dart';
import 'package:zephyron/widgets/chat/bubble.dart';
import 'package:zephyron/widgets/frame/sheet.dart';
import 'package:zephyron/widgets/chat/stamp.dart';
import 'package:zephyron/widgets/frame/plate.dart';

class Conversation extends StatefulWidget {
  final String? title;
  final String? id;

  const Conversation({super.key, this.title, this.id});

  @override
  State<Conversation> createState() => _Conversation();
}

class _Conversation extends State<Conversation> {
  final TextEditingController input = TextEditingController();
  final ScrollController scroll = ScrollController();
  final FocusNode focus = FocusNode();
  final Set<String> done = {};
  bool primed = false;
  bool away = false;
  bool recording = false;

  String get peer => widget.id ?? '';

  @override
  void initState() {
    super.initState();
    Courier.instance.focus = peer;
    Courier.instance.seen(peer);
    input.addListener(() => setState(() {}));
    scroll.addListener(() {
      final far = scroll.hasClients && scroll.offset > 320;
      if (far != away) setState(() => away = far);
    });
  }

  @override
  void dispose() {
    if (Courier.instance.focus == peer) Courier.instance.focus = null;
    input.dispose();
    scroll.dispose();
    focus.dispose();
    super.dispose();
  }

  void bottom() {
    if (!scroll.hasClients) return;
    scroll.animateTo(
      0,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;

    return ListenableBuilder(
      listenable: Listenable.merge([Courier.instance, Courier.instance.reach]),
      builder: (context, _) {
        final trustee = Courier.instance.roster[peer];
        final name = trustee?.label ?? widget.title ?? 'Chat';
        final thread = Courier.instance.threads[peer] ?? const <Message>[];
        final presence = Courier.instance.status(peer);
        final online = Courier.instance.online(peer);
        final incoming = Courier.instance.transfers.values
            .where((item) => item.peer == peer)
            .toList();
        final remaining = (presence.composing ? 1 : 0) + incoming.length;
        final ready = input.text.trim().isNotEmpty;
        final availability = trustee?.availability ?? Availability.available;
        final caption = Courier.instance.reach.value != Reach.online
            ? 'waiting for Tor…'
            : presence.composing
            ? 'typing…'
            : online && availability != Availability.available
            ? availability.label.toLowerCase()
            : online
            ? presence.latency != null
                  ? 'online · ${presence.latency} ms'
                  : 'online'
            : trustee != null && trustee.mood.isNotEmpty
            ? trustee.mood
            : presence.seen != null && availability != Availability.invisible
            ? 'last seen ${ago(presence.seen!)}'
            : 'end-to-end over Tor';

        if (!primed) {
          done.addAll(thread.map((item) => item.id));
          primed = true;
        }

        return Scaffold(
          backgroundColor: Theme.of(context).colorScheme.surface,
          appBar: AppBar(
            titleSpacing: 8,
            centerTitle: false,
            leading: BackButton(onPressed: () => Navigator.maybePop(context)),
            title: Plate(
              face: Hero(
                tag: 'avatar:$peer',
                child: Portrait(address: peer, size: 34),
              ),
              name: name,
              caption: caption,
              live: presence.composing,
              open: trustee == null
                  ? null
                  : () => Navigator.pushNamed(
                      context,
                      '/dashboard/chats/peer/node',
                      arguments: {'peer': peer},
                    ),
            ),
            actions: [
              if (trustee != null && trustee.fuse > 0)
                IconButton(
                  tooltip:
                      'Messages disappear after ${Fuse.of(trustee.fuse).label}',
                  style: Palette.round(Theme.of(context).colorScheme),
                  icon: const StopwatchBoldDuotoneIcon(),
                  onPressed: () async {
                    final chosen = await Sheets.fuse(
                      context,
                      current: Fuse.of(trustee.fuse),
                    );
                    if (chosen != null) {
                      await Courier.instance.fuse(peer, chosen.seconds);
                    }
                  },
                ),
              if (trustee != null && trustee.trusted)
                IconButton(
                  tooltip: 'Voice Call',
                  style: Palette.round(Theme.of(context).colorScheme),
                  icon: const PhoneRoundedBoldDuotoneIcon(),
                  onPressed: () => Navigator.pushNamed(
                    context,
                    '/dashboard/chats/peer/call',
                    arguments: {'peer': peer},
                  ),
                ),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: ColoredBox(
                  color: Theme.of(context).colorScheme.surface,
                  child: Stack(
                    children: [
                      if (thread.isEmpty && remaining == 0)
                        Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(40),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Portrait(address: peer, size: 72),
                                const SizedBox(height: 16),
                                Text(
                                  'Say hi to $name',
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Messages, photos and files are signed with your identity key '
                                  'and travel straight to their onion service. They wait here '
                                  'until your trustee comes online.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      else
                        ListView.builder(
                          controller: scroll,
                          reverse: true,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                          itemCount: thread.length + remaining + 1,
                          itemBuilder: (context, index) {
                            if (index == thread.length + remaining) {
                              return const Slip(
                                'Messages and calls are end-to-end encrypted and travel over Tor.',
                                icon: LockKeyholeMinimalisticBoldDuotoneIcon(),
                              );
                            }
                            if (presence.composing) {
                              if (index == 0) return const Typing();
                              index -= 1;
                            }
                            if (index < incoming.length) {
                              final transfer = incoming[index];
                              return Align(
                                alignment: Alignment.centerLeft,
                                child: Container(
                                  width: 240,
                                  margin: const EdgeInsets.only(top: 8),
                                  padding: const EdgeInsets.fromLTRB(
                                    14,
                                    12,
                                    14,
                                    12,
                                  ),
                                  decoration: Bubble.style(
                                    Theme.of(context).colorScheme,
                                    mine: false,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Sign(
                                            transfer.kind == Kind.file
                                                ? const DownloadMinimalisticBoldDuotoneIcon()
                                                : const GalleryBoldDuotoneIcon(),
                                            size: 18,
                                            color: Theme.of(
                                              context,
                                            ).colorScheme.onSurface,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              'Receiving ${switch (transfer.kind) {
                                                Kind.image => 'photo',
                                                Kind.gif => 'GIF',
                                                _ => transfer.name,
                                              }}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            '${(transfer.progress * 100).round()}%',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(4),
                                        child: LinearProgressIndicator(
                                          value: transfer.progress,
                                          minHeight: 4,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }
                            index -= incoming.length;

                            final position = thread.length - 1 - index;
                            final message = thread[position];
                            final previous = position > 0
                                ? thread[position - 1]
                                : null;
                            final next = position < thread.length - 1
                                ? thread[position + 1]
                                : null;
                            final dawn =
                                previous == null ||
                                day(previous.time) != day(message.time);
                            final above = !dawn && paired(previous, message);
                            final below = paired(next, message);
                            final fresh = !done.contains(message.id);
                            done.add(message.id);

                            final mine = message.mine;
                            final radius = Bubble.corners(
                              mine: mine,
                              above: above,
                              below: below,
                            );
                            final foreground = Bubble.ink(
                              Theme.of(context).colorScheme,
                              mine: mine,
                            );
                            final progress =
                                Courier.instance.progress[message.id];
                            final pending =
                                mine &&
                                message.status.index < Status.delivered.index;

                            Widget body;
                            if (message.media) {
                              final limit = (width * 0.68).clamp(160.0, 300.0);
                              body = ClipRRect(
                                borderRadius: radius,
                                child: Wash(
                                  mine: mine,
                                  child: SizedBox(
                                    width: limit,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Frame(
                                          message: message,
                                          author: mine ? 'You' : name,
                                          limit: limit,
                                        ),
                                        if (message.text.isNotEmpty)
                                          Padding(
                                            padding: Bubble.padding,
                                            child: Text(
                                              message.text,
                                              style: Bubble.text(
                                                Theme.of(context).colorScheme,
                                                mine: mine,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            } else if (message.kind == Kind.video) {
                              final limit = (width * 0.68).clamp(180.0, 300.0);
                              body = ClipRRect(
                                borderRadius: radius,
                                child: Wash(
                                  mine: mine,
                                  child: SizedBox(
                                    width: limit,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Reel(message: message, width: limit),
                                        if (message.text.isNotEmpty)
                                          Padding(
                                            padding: Bubble.padding,
                                            child: Text(
                                              message.text,
                                              style: Bubble.text(
                                                Theme.of(context).colorScheme,
                                                mine: mine,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            } else if (message.kind == Kind.voice) {
                              body = Wash(
                                mine: mine,
                                radius: radius,
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    8,
                                    8,
                                    14,
                                    8,
                                  ),
                                  child: Memo(
                                    message: message,
                                    foreground: foreground,
                                  ),
                                ),
                              );
                            } else if (message.kind == Kind.text &&
                                Bubble.large(message.text)) {
                              body = Text(
                                message.text,
                                style: const TextStyle(
                                  fontSize: 34,
                                  height: 1.2,
                                ),
                              );
                            } else if (message.kind == Kind.text) {
                              body = Wash(
                                mine: mine,
                                radius: radius,
                                child: Padding(
                                  padding: Bubble.padding,
                                  child: Text(
                                    message.text,
                                    textWidthBasis: TextWidthBasis.longestLine,
                                    style: Bubble.text(
                                      Theme.of(context).colorScheme,
                                      mine: mine,
                                    ),
                                  ),
                                ),
                              );
                            } else if (message.kind == Kind.file) {
                              final extension = message.name.contains('.')
                                  ? message.name.split('.').last.toUpperCase()
                                  : 'FILE';
                              body = Wash(
                                mine: mine,
                                radius: radius,
                                child: Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      InkWell(
                                        borderRadius: BorderRadius.circular(12),
                                        onTap: () =>
                                            Viewer.export(context, message),
                                        child: SizedBox(
                                          width: 230,
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Container(
                                                    width: 40,
                                                    height: 40,
                                                    alignment: Alignment.center,
                                                    decoration: BoxDecoration(
                                                      color: foreground
                                                          .withValues(
                                                            alpha: 0.14,
                                                          ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            8,
                                                          ),
                                                    ),
                                                    child: Text(
                                                      extension.length > 4
                                                          ? extension.substring(
                                                              0,
                                                              4,
                                                            )
                                                          : extension,
                                                      style: TextStyle(
                                                        color: foreground,
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 12),
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Text(
                                                          message.name,
                                                          maxLines: 2,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            color: foreground,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          height: 2,
                                                        ),
                                                        Text(
                                                          measure(message.size),
                                                          style: TextStyle(
                                                            color: foreground
                                                                .withValues(
                                                                  alpha: 0.7,
                                                                ),
                                                            fontSize: 12,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              if (pending &&
                                                  progress != null &&
                                                  progress < 1) ...[
                                                const SizedBox(height: 8),
                                                ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                  child:
                                                      LinearProgressIndicator(
                                                        value: progress,
                                                        minHeight: 4,
                                                        color: foreground,
                                                        backgroundColor:
                                                            foreground
                                                                .withValues(
                                                                  alpha: 0.2,
                                                                ),
                                                      ),
                                                ),
                                              ],
                                              if (message.text.isNotEmpty) ...[
                                                const SizedBox(height: 8),
                                                Text(
                                                  message.text,
                                                  style: TextStyle(
                                                    color: foreground,
                                                    fontSize: 15,
                                                    height: 1.3,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            } else if (message.kind == Kind.call) {
                              final missed = message.meta['missed'] == true;
                              body = GestureDetector(
                                onTap: trustee?.trusted == true
                                    ? () => Navigator.pushNamed(
                                        context,
                                        '/dashboard/chats/peer/call',
                                        arguments: {'peer': message.peer},
                                      )
                                    : null,
                                child: Wash(
                                  mine: mine,
                                  radius: radius,
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      12,
                                      10,
                                      12,
                                      10,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Sign(
                                          mine
                                              ? const OutgoingCallRoundedBoldDuotoneIcon()
                                              : missed
                                              ? const CallCancelRoundedBoldDuotoneIcon()
                                              : const IncomingCallRoundedBoldDuotoneIcon(),
                                          size: 20,
                                          color: !mine && missed
                                              ? Theme.of(
                                                  context,
                                                ).colorScheme.error
                                              : foreground,
                                        ),
                                        const SizedBox(width: 10),
                                        Flexible(
                                          child: Text(
                                            message.preview,
                                            style: TextStyle(
                                              color: foreground,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            } else if (message.kind == Kind.invite) {
                              body = Invitation(
                                message: message,
                                foreground: foreground,
                                mine: mine,
                                radius: radius,
                              );
                            } else {
                              final address =
                                  message.meta['address'] as String? ?? '';
                              final shared =
                                  message.meta['name'] as String? ?? '';
                              final known = Courier.instance.roster[address];
                              final yourself =
                                  address == Courier.instance.self?.address;
                              final label = shared.isNotEmpty
                                  ? shared
                                  : address.length > 10
                                  ? address.substring(0, 10)
                                  : address;
                              body = Wash(
                                mine: mine,
                                radius: radius,
                                child: Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SizedBox(
                                        width: 230,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Avatar(
                                                  label: label,
                                                  size: 40,
                                                  image: known?.avatar,
                                                ),
                                                const SizedBox(width: 12),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        label,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          color: foreground,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                      ),
                                                      Text(
                                                        'Shared trustee',
                                                        style: TextStyle(
                                                          color: foreground
                                                              .withValues(
                                                                alpha: 0.7,
                                                              ),
                                                          fontSize: 12,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 10),
                                            SizedBox(
                                              width: double.infinity,
                                              child: TextButton(
                                                style: TextButton.styleFrom(
                                                  foregroundColor: foreground,
                                                  disabledForegroundColor:
                                                      foreground.withValues(
                                                        alpha: 0.6,
                                                      ),
                                                  backgroundColor: foreground
                                                      .withValues(alpha: 0.12),
                                                ),
                                                onPressed: yourself
                                                    ? null
                                                    : () async {
                                                        if (known != null &&
                                                            known.trusted) {
                                                          Navigator.pushNamed(
                                                            context,
                                                            '/dashboard/chats/peer',
                                                            arguments: {
                                                              'peer': address,
                                                            },
                                                          );
                                                          return;
                                                        }
                                                        await Courier.instance
                                                            .add(
                                                              address,
                                                              shared,
                                                            );
                                                        if (!context.mounted) {
                                                          return;
                                                        }
                                                        ScaffoldMessenger.of(
                                                          context,
                                                        ).showSnackBar(
                                                          SnackBar(
                                                            behavior:
                                                                SnackBarBehavior
                                                                    .floating,
                                                            content: Text(
                                                              '$label is now a trustee',
                                                            ),
                                                          ),
                                                        );
                                                      },
                                                child: Text(
                                                  yourself
                                                      ? 'This is you'
                                                      : known != null &&
                                                            known.trusted
                                                      ? 'Message'
                                                      : 'Add as trustee',
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }

                            Widget bubble = Align(
                              alignment: mine
                                  ? Alignment.centerRight
                                  : Alignment.centerLeft,
                              child: Padding(
                                padding: EdgeInsets.only(
                                  top: above
                                      ? 2
                                      : previous?.mine == mine
                                      ? 8
                                      : 14,
                                ),
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: width * 0.76,
                                  ),
                                  child: Column(
                                    crossAxisAlignment: mine
                                        ? CrossAxisAlignment.end
                                        : CrossAxisAlignment.start,
                                    children: [
                                      GestureDetector(
                                        onLongPress: () {
                                          if (Courier
                                              .instance
                                              .preferences
                                              .haptics) {
                                            HapticFeedback.selectionClick();
                                          }
                                          Sheets.actions(
                                            context,
                                            items: [
                                              if (message.text.isNotEmpty)
                                                Command(
                                                  icon:
                                                      const CopyBoldDuotoneIcon(),
                                                  label: 'Copy text',
                                                  run: () {
                                                    Clipboard.setData(
                                                      ClipboardData(
                                                        text: message.text,
                                                      ),
                                                    );
                                                    ScaffoldMessenger.of(
                                                      context,
                                                    ).showSnackBar(
                                                      SnackBar(
                                                        behavior:
                                                            SnackBarBehavior
                                                                .floating,
                                                        duration:
                                                            const Duration(
                                                              seconds: 2,
                                                            ),
                                                        content: const Text(
                                                          'Copied',
                                                        ),
                                                      ),
                                                    );
                                                  },
                                                ),
                                              if (message.attachment)
                                                Command(
                                                  icon:
                                                      const ExportBoldDuotoneIcon(),
                                                  label: 'Share or save',
                                                  run: () => Viewer.export(
                                                    context,
                                                    message,
                                                  ),
                                                ),
                                              if (pending)
                                                Command(
                                                  icon:
                                                      const RefreshBoldDuotoneIcon(),
                                                  label: 'Retry now',
                                                  run: () => Courier.instance
                                                      .flush(peer),
                                                ),
                                              Command(
                                                icon:
                                                    const TrashBinMinimalisticBoldDuotoneIcon(),
                                                label: 'Delete for me',
                                                destructive: true,
                                                run: () => Courier.instance
                                                    .erase(message),
                                              ),
                                            ],
                                          );
                                        },
                                        child: body,
                                      ),
                                      if (!below)
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                            4,
                                            4,
                                            4,
                                            0,
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                clock(message.time),
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                  fontFeatures: const [
                                                    FontFeature.tabularFigures(),
                                                  ],
                                                ),
                                              ),
                                              if (message.mine) ...[
                                                const SizedBox(width: 4),
                                                Tick(
                                                  status: message.status,
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                  highlight: Theme.of(
                                                    context,
                                                  ).colorScheme.primary,
                                                  size: 14,
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );

                            if (fresh &&
                                !MediaQuery.disableAnimationsOf(context)) {
                              bubble = TweenAnimationBuilder<double>(
                                tween: Tween(begin: 0, end: 1),
                                duration: const Duration(milliseconds: 260),
                                curve: Curves.easeOutCubic,
                                child: bubble,
                                builder: (context, value, child) => Opacity(
                                  opacity: value,
                                  child: Transform.translate(
                                    offset: Offset(0, 14 * (1 - value)),
                                    child: Transform.scale(
                                      scale: 0.94 + 0.06 * value,
                                      alignment: mine
                                          ? Alignment.bottomRight
                                          : Alignment.bottomLeft,
                                      child: child,
                                    ),
                                  ),
                                ),
                              );
                            }

                            return Column(
                              key: ValueKey(message.id),
                              children: [
                                if (dawn) Slip(heading(message.time)),
                                bubble,
                              ],
                            );
                          },
                        ),
                      Positioned(
                        right: 16,
                        bottom: 12,
                        child: AnimatedScale(
                          scale: away ? 1 : 0,
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOutBack,
                          child: FloatingActionButton.small(
                            heroTag: null,
                            elevation: 0,
                            highlightElevation: 0,
                            shape: const CircleBorder(),
                            backgroundColor: Theme.of(
                              context,
                            ).colorScheme.surfaceContainerHighest,
                            foregroundColor: Theme.of(
                              context,
                            ).colorScheme.onSurface,
                            onPressed: bottom,
                            child: const AltArrowDownLinearIcon(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (trustee != null && trustee.stranger)
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(Palette.block),
                  ),
                  child: Column(
                    children: [
                      const Text(
                        'Message request',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Replying adds them as a trustee',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                backgroundColor: Theme.of(
                                  context,
                                ).colorScheme.surfaceContainerHighest,
                                foregroundColor: Theme.of(
                                  context,
                                ).colorScheme.error,
                              ),
                              onPressed: () async {
                                final sure = await Sheets.confirm(
                                  context,
                                  title: 'Block this sender?',
                                  message:
                                      'Nothing from this discovery key will reach you until you unblock it.',
                                  action: 'Block',
                                );
                                if (!sure) return;
                                await Courier.instance.trust(
                                  peer,
                                  Trust.blocked,
                                );
                                if (context.mounted) {
                                  Navigator.maybePop(context);
                                }
                              },
                              child: const Text('Block'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton(
                              onPressed: () =>
                                  Courier.instance.trust(peer, Trust.trustee),
                              child: const Text('Accept'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
                  child: recording
                      ? Recorder(
                          done: (Recording take) async {
                            setState(() => recording = false);
                            try {
                              await Courier.instance.attach(
                                peer,
                                take.bytes,
                                kind: Kind.voice,
                                name:
                                    'voice-${DateTime.now().millisecondsSinceEpoch}.m4a',
                                mime: 'audio/mp4',
                                duration: take.duration.inMilliseconds,
                              );
                              if (Courier.instance.preferences.haptics) {
                                HapticFeedback.lightImpact();
                              }
                              bottom();
                            } catch (_) {
                              if (!mounted) return;
                              ScaffoldMessenger.of(this.context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Could not send that voice message.',
                                  ),
                                ),
                              );
                            }
                          },
                          cancel: () => setState(() => recording = false),
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            IconButton(
                              tooltip: 'Attach',
                              style: Palette.round(
                                Theme.of(context).colorScheme,
                                size: 44,
                              ),
                              icon: const AddLinearIcon(),
                              onPressed: () => Attach.menu(context, peer),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 2),
                                child: TextField(
                                  controller: input,
                                  focusNode: focus,
                                  minLines: 1,
                                  maxLines: 6,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                  keyboardType: TextInputType.multiline,
                                  style: TextStyle(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurface,
                                    fontSize: Bubble.size,
                                  ),
                                  onChanged: (_) =>
                                      Courier.instance.typing(peer),
                                  decoration: Palette.field(
                                    context,
                                    'Message…',
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            AnimatedScale(
                              scale: ready ? 1 : 0.9,
                              duration: const Duration(milliseconds: 200),
                              curve: Curves.easeOutBack,
                              child: !ready
                                  ? IconButton(
                                      tooltip: 'Record voice message',
                                      style: Palette.solid(
                                        Theme.of(context).colorScheme,
                                      ),
                                      icon: const MicrophoneBoldDuotoneIcon(),
                                      onPressed: () async {
                                        if (Courier
                                            .instance
                                            .preferences
                                            .haptics) {
                                          HapticFeedback.selectionClick();
                                        }
                                        if (!(await Consent.microphone.fetch(
                                              context,
                                            )) ||
                                            !mounted) {
                                          return;
                                        }
                                        setState(() => recording = true);
                                      },
                                    )
                                  : IconButton.filled(
                                      tooltip: 'Send',
                                      style: Palette.solid(
                                        Theme.of(context).colorScheme,
                                      ),
                                      icon: const Plane2BoldDuotoneIcon(),
                                      onPressed: ready
                                          ? () {
                                              if (Courier
                                                  .instance
                                                  .preferences
                                                  .haptics) {
                                                HapticFeedback.lightImpact();
                                              }
                                              Courier.instance.send(
                                                peer,
                                                input.text,
                                              );
                                              input.clear();
                                              bottom();
                                            }
                                          : null,
                                    ),
                            ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

bool paired(Message? one, Message second) =>
    one != null &&
    one.mine == second.mine &&
    (!second.mine || one.status == second.status) &&
    day(one.time) == day(second.time) &&
    clock(one.time) == clock(second.time);

class Frame extends StatefulWidget {
  final Message message;
  final String author;
  final double limit;

  const Frame({
    super.key,
    required this.message,
    required this.author,
    required this.limit,
  });

  @override
  State<Frame> createState() => _Frame();
}

class _Frame extends State<Frame> {
  late final Future<Uint8List> bytes = Locker.load(widget.message);

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final ratio = message.width > 0 && message.height > 0
        ? (message.width / message.height).clamp(0.5, 2.2)
        : 1.0;
    final width = widget.limit;
    final height = (width / ratio).clamp(120.0, 360.0);
    final progress = Courier.instance.progress[message.id];
    final pending =
        message.mine && message.status.index < Status.delivered.index;

    return SizedBox(
      width: width,
      height: height,
      child: FutureBuilder<Uint8List>(
        future: bytes,
        builder: (context, snapshot) {
          final data = snapshot.data;
          return Stack(
            fit: StackFit.expand,
            children: [
              if (data != null)
                GestureDetector(
                  onTap: () => Navigator.of(context).push(
                    PageRouteBuilder<void>(
                      opaque: false,
                      barrierColor: Colors.black,
                      transitionDuration: const Duration(milliseconds: 220),
                      reverseTransitionDuration: const Duration(
                        milliseconds: 180,
                      ),
                      pageBuilder: (_, _, _) => Viewer(
                        message: message,
                        bytes: data,
                        author: widget.author,
                      ),
                      transitionsBuilder: (_, animation, _, child) =>
                          FadeTransition(opacity: animation, child: child),
                    ),
                  ),
                  child: Hero(
                    tag: 'media:${message.id}',
                    child: Image.memory(
                      data,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      cacheWidth:
                          (width * MediaQuery.devicePixelRatioOf(context))
                              .round(),
                    ),
                  ),
                )
              else
                Container(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  alignment: Alignment.center,
                  child: snapshot.hasError
                      ? GalleryXBoldDuotoneIcon(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        )
                      : null,
                ),
              if (message.kind == Kind.gif)
                Positioned(
                  left: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'GIF',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ),
              if (pending && progress != null && progress < 1)
                Center(
                  child: Container(
                    width: 52,
                    height: 52,
                    padding: const EdgeInsets.all(8),
                    decoration: const BoxDecoration(
                      color: Colors.black45,
                      shape: BoxShape.circle,
                    ),
                    child: CircularProgressIndicator(
                      value: progress,
                      strokeWidth: 3,
                      color: Colors.white,
                      backgroundColor: Colors.white24,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class Typing extends StatefulWidget {
  const Typing({super.key});

  @override
  State<Typing> createState() => _Typing();
}

class _Typing extends State<Typing> with SingleTickerProviderStateMixin {
  late final AnimationController wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  )..repeat();

  @override
  void dispose() {
    wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        decoration: Bubble.style(Theme.of(context).colorScheme, mine: false),
        child: AnimatedBuilder(
          animation: wave,
          builder: (context, _) {
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: List.generate(3, (index) {
                final phase = (wave.value - index * 0.18) % 1.0;
                final offset = phase < 0.5 ? phase * 2 : (1 - phase) * 2;
                return Container(
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  width: 6,
                  height: 6,
                  transform: Matrix4.translationValues(0, -3 * offset, 0),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Theme.of(context).colorScheme.onSurfaceVariant
                        .withValues(alpha: 0.4 + 0.5 * offset),
                  ),
                );
              }),
            );
          },
        ),
      ),
    );
  }
}
