import 'package:flutter/material.dart';
import 'package:zephyron/app/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_solar_icons/bold_duotone/copy.dart';
import 'package:flutter_solar_icons/bold_duotone/lock_keyhole_minimalistic.dart';
import 'package:flutter_solar_icons/bold_duotone/phone_calling_rounded.dart';
import 'package:flutter_solar_icons/bold_duotone/phone_rounded.dart';
import 'package:flutter_solar_icons/bold_duotone/plane_2.dart';
import 'package:zephyron/app/dashboard/communities/page.dart';
import 'package:zephyron/app/dashboard/communities/community/channel/podcast.dart';
import 'package:zephyron/app/dashboard/communities/community/channel/voice.dart';
import 'package:zephyron/models/community/enums.dart';
import 'package:zephyron/models/community/community.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/transport/mesh.dart';
import 'package:zephyron/services/media/stage.dart';
import 'package:zephyron/widgets/person/avatar.dart';
import 'package:zephyron/widgets/chat/bubble.dart';
import 'package:zephyron/widgets/frame/sheet.dart';
import 'package:zephyron/widgets/chat/stamp.dart';
import 'package:zephyron/widgets/frame/plate.dart';

class Board extends StatefulWidget {
  final String? community;
  final String? channel;

  const Board({super.key, this.community, this.channel});

  @override
  State<Board> createState() => _Board();
}

class _Board extends State<Board> {
  final TextEditingController draft = TextEditingController();
  final FocusNode focus = FocusNode();
  bool sending = false;

  @override
  void dispose() {
    draft.dispose();
    focus.dispose();
    super.dispose();
  }

  Future<void> send(Community community, Room room) async {
    final text = draft.text.trim();
    if (text.isEmpty || sending) return;
    setState(() => sending = true);
    draft.clear();
    try {
      await Mesh.instance.say(community, room.id, text);
      if (Courier.instance.preferences.haptics) HapticFeedback.lightImpact();
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        Mesh.instance,
        Courier.instance,
        Stage.instance,
      ]),
      builder: (context, _) {
        final community = Mesh.instance.communities[widget.community];
        final rooms = community == null
            ? const <Room>[]
            : Mesh.instance
                  .rooms(community.id)
                  .where((item) => item.id == widget.channel);
        if (community == null || rooms.isEmpty) {
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: Text(
                'This channel is gone.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          );
        }
        final room = rooms.first;
        if (room.kind == Space.podcast) {
          return Podcast(community: community, room: room);
        }
        if (room.kind == Space.voice) {
          return Voice(community: community, room: room);
        }
        final posts = Mesh.instance.messages(community.id, room.id);
        final members = Mesh.instance.members(community.id).length;

        return Scaffold(
          backgroundColor: Theme.of(context).colorScheme.surface,
          appBar: AppBar(
            titleSpacing: Navigator.canPop(context) ? 8 : null,
            centerTitle: false,
            title: Plate(
              face: community.group
                  ? Crest(
                      label: community.name,
                      image: community.icon,
                      size: 34,
                    )
                  : SizedBox.square(
                      dimension: 34,
                      child: Center(
                        child: Mark(
                          kind: room.kind,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
              name: community.group ? community.name : room.name,
              caption: community.group
                  ? '$members ${members == 1 ? 'member' : 'members'}'
                  : community.name,
              open: () => Navigator.pushNamed(
                context,
                '/dashboard/communities/community',
                arguments: {'community': community.id},
              ),
            ),
            actions: [
              if (community.group)
                IconButton(
                  tooltip: 'Group Call',
                  style: Palette.round(Theme.of(context).colorScheme),
                  icon: const PhoneRoundedBoldDuotoneIcon(),
                  onPressed: () => Voice.show(context, community),
                ),
            ],
          ),
          body: Column(
            children: [
              if (community.group)
                ...() {
                  final self = Courier.instance.self?.address;
                  final count = Stage.instance
                      .seated(community.general)
                      .keys
                      .where((address) => address != self)
                      .length;
                  if (count == 0 || Stage.instance.room == community.general) {
                    return const <Widget>[];
                  }
                  return [
                    Container(
                      margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                      padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(Palette.corner),
                      ),
                      child: Row(
                        children: [
                          const PhoneCallingRoundedBoldDuotoneIcon(
                            color: Color(0xFF2E9E57),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Call in progress · $count ${count == 1 ? 'person' : 'people'}',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                          TextButton(
                            onPressed: () => Voice.show(context, community),
                            child: const Text('Join'),
                          ),
                        ],
                      ),
                    ),
                  ];
                }(),
              Expanded(
                child: Material(
                  color: Theme.of(context).colorScheme.surface,
                  child: posts.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(40),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (community.group)
                                  Crest(
                                    label: community.name,
                                    image: community.icon,
                                    size: 72,
                                  )
                                else
                                  Container(
                                    width: 72,
                                    height: 72,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.surfaceContainer,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Mark(
                                      kind: room.kind,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurface,
                                    ),
                                  ),
                                const SizedBox(height: 16),
                                Text(
                                  community.group
                                      ? 'Welcome to ${community.name}'
                                      : 'Welcome to #${room.name}',
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  community.group
                                      ? 'This is the start of the group. Only the people in it can read what is said here.'
                                      : 'This is the start of the channel. Messages are encrypted with the community key and passed between members over Tor.',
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
                      : ListView.builder(
                          reverse: true,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                          itemCount: posts.length + (community.group ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (index == posts.length) {
                              return const Slip(
                                'Only the people in this group can read what is said here.',
                                icon: LockKeyholeMinimalisticBoldDuotoneIcon(),
                              );
                            }
                            final post = posts[posts.length - 1 - index];
                            final previous = posts.length - 2 - index >= 0
                                ? posts[posts.length - 2 - index]
                                : null;
                            final grouped =
                                previous != null &&
                                previous.author == post.author &&
                                day(previous.time) == day(post.time) &&
                                post.time.difference(previous.time).inMinutes <
                                    5;
                            final dawn =
                                previous == null ||
                                day(previous.time) != day(post.time);
                            final yourself =
                                post.author == Courier.instance.self?.address;
                            final trustee =
                                Courier.instance.roster[post.author];
                            final member = Mesh.instance
                                .members(community.id)
                                .where((item) => item.address == post.author);
                            final name = Mesh.instance.called(
                              community.id,
                              post.author,
                            );
                            final portrait = trustee != null
                                ? Portrait(
                                    address: post.author,
                                    size: community.group ? 28 : 38,
                                    presence: !community.group,
                                  )
                                : Avatar(
                                    label: name,
                                    size: community.group ? 28 : 38,
                                    image: yourself
                                        ? Courier.instance.me.avatar
                                        : member.isEmpty
                                        ? null
                                        : member.first.avatar,
                                  );

                            if (community.group) {
                              final after = index > 0
                                  ? posts[posts.length - index]
                                  : null;
                              final below =
                                  after != null &&
                                  after.author == post.author &&
                                  day(after.time) == day(post.time) &&
                                  after.time.difference(post.time).inMinutes <
                                      5;
                              return Column(
                                children: [
                                  if (dawn) Slip(heading(post.time)),
                                  Padding(
                                    padding: EdgeInsets.only(
                                      top: grouped ? 2 : 14,
                                    ),
                                    child: Column(
                                      crossAxisAlignment: yourself
                                          ? CrossAxisAlignment.end
                                          : CrossAxisAlignment.start,
                                      children: [
                                        if (!yourself && !grouped)
                                          Padding(
                                            padding: EdgeInsets.only(
                                              left: yourself ? 0 : 40,
                                              right: yourself ? 4 : 0,
                                            ).copyWith(bottom: 4),
                                            child: Text(
                                              name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: Theme.of(
                                                context,
                                              ).textTheme.bodySmall,
                                            ),
                                          ),
                                        Row(
                                          mainAxisAlignment: yourself
                                              ? MainAxisAlignment.end
                                              : MainAxisAlignment.start,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.end,
                                          children: [
                                            if (!yourself) ...[
                                              SizedBox(
                                                width: 28,
                                                child: below ? null : portrait,
                                              ),
                                              const SizedBox(width: 8),
                                            ],
                                            Flexible(
                                              child: ConstrainedBox(
                                                constraints: BoxConstraints(
                                                  maxWidth:
                                                      MediaQuery.sizeOf(
                                                        context,
                                                      ).width *
                                                      0.72,
                                                ),
                                                child: GestureDetector(
                                                  onLongPress: () {
                                                    if (Courier
                                                        .instance
                                                        .preferences
                                                        .haptics) {
                                                      HapticFeedback.selectionClick();
                                                    }
                                                    final messenger =
                                                        ScaffoldMessenger.of(
                                                          context,
                                                        );
                                                    Sheets.actions(
                                                      context,
                                                      items: [
                                                        Command(
                                                          icon:
                                                              const CopyBoldDuotoneIcon(),
                                                          label: 'Copy text',
                                                          run: () {
                                                            Clipboard.setData(
                                                              ClipboardData(
                                                                text: post.text,
                                                              ),
                                                            );
                                                            messenger.showSnackBar(
                                                              const SnackBar(
                                                                duration:
                                                                    Duration(
                                                                      seconds:
                                                                          2,
                                                                    ),
                                                                content: Text(
                                                                  'Copied',
                                                                ),
                                                              ),
                                                            );
                                                          },
                                                        ),
                                                      ],
                                                    );
                                                  },
                                                  child: Bubble.large(post.text)
                                                      ? Text(
                                                          post.text,
                                                          style:
                                                              const TextStyle(
                                                                fontSize: 34,
                                                                height: 1.2,
                                                              ),
                                                        )
                                                      : Wash(
                                                          mine: yourself,
                                                          radius:
                                                              Bubble.corners(
                                                                mine: yourself,
                                                                above: grouped,
                                                                below: below,
                                                              ),
                                                          child: Padding(
                                                            padding:
                                                                Bubble.padding,
                                                            child: Text(
                                                              post.text,
                                                              textWidthBasis:
                                                                  TextWidthBasis
                                                                      .longestLine,
                                                              style: Bubble.text(
                                                                Theme.of(
                                                                  context,
                                                                ).colorScheme,
                                                                mine: yourself,
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (!below)
                                          Padding(
                                            padding: EdgeInsets.only(
                                              left: yourself ? 0 : 40,
                                              right: yourself ? 4 : 0,
                                            ).copyWith(top: 4),
                                            child: Text(
                                              clock(post.time),
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                    fontSize: 11.5,
                                                    fontFeatures: const [
                                                      FontFeature.tabularFigures(),
                                                    ],
                                                  ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              );
                            }

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (dawn) Slip(heading(post.time)),
                                Padding(
                                  padding: EdgeInsets.only(
                                    top: grouped ? 3 : 14,
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      SizedBox(
                                        width: 38,
                                        child: grouped ? null : portrait,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            if (!grouped)
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                  bottom: 2,
                                                ),
                                                child: Row(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment
                                                          .baseline,
                                                  textBaseline:
                                                      TextBaseline.alphabetic,
                                                  children: [
                                                    Flexible(
                                                      child: Text(
                                                        name,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: Theme.of(context)
                                                            .textTheme
                                                            .titleSmall
                                                            ?.copyWith(
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                            ),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    Text(
                                                      clock(post.time),
                                                      style: Theme.of(
                                                        context,
                                                      ).textTheme.labelSmall,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            SelectableText(
                                              post.text,
                                              style: Bubble.text(
                                                Theme.of(context).colorScheme,
                                                mine: false,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 14, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: TextField(
                            controller: draft,
                            focusNode: focus,
                            minLines: 1,
                            maxLines: 6,
                            maxLength: Mesh.limit,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: Palette.field(
                              context,
                              community.group
                                  ? 'Message ${community.name}'
                                  : 'Message #${room.name}',
                            ),
                            onChanged: (_) => setState(() {}),
                            onSubmitted: (_) => send(community, room),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton.filled(
                        tooltip: 'Send',
                        style: Palette.solid(Theme.of(context).colorScheme),
                        onPressed: draft.text.trim().isEmpty || sending
                            ? null
                            : () => send(community, room),
                        icon: const Plane2BoldDuotoneIcon(),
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
