import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/archive.dart';
import 'package:flutter_solar_icons/bold_duotone/archive_up.dart';
import 'package:flutter_solar_icons/bold_duotone/broom.dart';
import 'package:flutter_solar_icons/bold_duotone/chat_round_dots.dart';
import 'package:flutter_solar_icons/bold_duotone/clapperboard_play.dart';
import 'package:flutter_solar_icons/bold_duotone/file_text.dart';
import 'package:flutter_solar_icons/bold_duotone/forbidden_circle.dart';
import 'package:flutter_solar_icons/bold_duotone/gallery.dart';
import 'package:flutter_solar_icons/bold_duotone/info_circle.dart';
import 'package:flutter_solar_icons/bold_duotone/pen_new_square.dart';
import 'package:flutter_solar_icons/bold_duotone/pin.dart';
import 'package:flutter_solar_icons/bold_duotone/trash_bin_minimalistic.dart';
import 'package:flutter_solar_icons/bold_duotone/user_rounded.dart';
import 'package:flutter_solar_icons/bold_duotone/user_search.dart';
import 'package:flutter_solar_icons/bold_duotone/users_group_rounded.dart';
import 'package:flutter_solar_icons/linear/add.dart';
import 'package:flutter_solar_icons/linear/check.dart';
import 'package:flutter_solar_icons/linear/check_read.dart';
import 'package:flutter_solar_icons/linear/clock_circle.dart';
import 'package:zephyron/app/dashboard/chats/compose.dart';
import 'package:zephyron/app/dashboard/chats/enums.dart';
import 'package:zephyron/models/chat/enums.dart';
import 'package:zephyron/models/community/enums.dart';
import 'package:zephyron/models/person/enums.dart';
import 'package:zephyron/models/community/community.dart';
import 'package:zephyron/models/person/trustee.dart';
import 'package:zephyron/services/transport/mesh.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/widgets/person/avatar.dart';
import 'package:zephyron/widgets/person/beacon.dart';
import 'package:zephyron/widgets/frame/section.dart';
import 'package:zephyron/widgets/frame/sheet.dart';
import 'package:zephyron/widgets/frame/sign.dart';
import 'package:zephyron/widgets/chat/stamp.dart';

class Chats extends StatefulWidget {
  const Chats({super.key});

  @override
  State<Chats> createState() => _Chats();
}

class _Chats extends State<Chats> {
  final TextEditingController search = TextEditingController();
  final Set<String> visible = {};
  Filter filter = Filter.all;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> compose() => Sheets.actions(
    context,
    items: [
      Command(
        icon: const ChatRoundDotsBoldDuotoneIcon(),
        label: 'New Chat',
        run: () async {
          final trustee = await Compose.show(context);
          if (trustee == null || !mounted) return;
          Navigator.pushNamed(
            context,
            '/dashboard/chats/peer',
            arguments: {'peer': trustee.address},
          );
        },
      ),
      Command(
        icon: const UsersGroupRoundedBoldDuotoneIcon(),
        label: 'New Group',
        run: () => Navigator.pushNamed(context, '/dashboard/chats/group'),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: Masthead(
        'Chats',
        actions: [
          IconButton(
            style: Palette.round(Theme.of(context).colorScheme),
            icon: const UserSearchBoldDuotoneIcon(),
            tooltip: 'Discover People',
            onPressed: () => Navigator.pushNamed(
              context,
              '/dashboard/communities/discover',
              arguments: {'shelf': Shelf.person},
            ),
          ),
          IconButton(
            style: Palette.round(Theme.of(context).colorScheme),
            icon: const PenNewSquareBoldDuotoneIcon(),
            onPressed: compose,
            tooltip: 'New Conversation',
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([Courier.instance, Mesh.instance]),
        builder: (context, _) {
          final query = search.text.trim().toLowerCase();
          final list =
              Courier.instance.roster.values.where((trustee) {
                if (trustee.blocked != (filter == Filter.blocked)) {
                  return false;
                }
                if (filter == Filter.requests && !trustee.stranger) {
                  return false;
                }
                if (filter != Filter.blocked &&
                    trustee.archived != (filter == Filter.archived)) {
                  return false;
                }
                if (filter == Filter.unread &&
                    Courier.instance.unread(trustee.address) == 0) {
                  return false;
                }
                if (filter == Filter.pinned && !trustee.pinned) {
                  return false;
                }
                if (query.isEmpty) return true;
                return trustee.label.toLowerCase().contains(query) ||
                    trustee.address.contains(query) ||
                    (Courier.instance
                            .last(trustee.address)
                            ?.text
                            .toLowerCase()
                            .contains(query) ??
                        false);
              }).toList()..sort((alpha, beta) {
                if (alpha.pinned != beta.pinned) return alpha.pinned ? -1 : 1;
                final left =
                    Courier.instance.last(alpha.address)?.time ?? alpha.created;
                return (Courier.instance.last(beta.address)?.time ??
                        beta.created)
                    .compareTo(left);
              });
          final rooms =
              const {
                Filter.archived,
                Filter.unread,
                Filter.requests,
                Filter.blocked,
              }.contains(filter)
              ? const <Community>[]
              : Mesh.instance
                    .groups()
                    .where((group) => filter != Filter.pinned || group.pinned)
                    .where(
                      (group) =>
                          query.isEmpty ||
                          group.name.toLowerCase().contains(query),
                    )
                    .toList();
          bool pinned(Object entry) =>
              entry is Community ? entry.pinned : (entry as Trustee).pinned;
          final ordered =
              <Object>[if (filter != Filter.groups) ...list, ...rooms]
                ..sort((alpha, beta) {
                  if (pinned(alpha) != pinned(beta)) {
                    return pinned(alpha) ? -1 : 1;
                  }
                  return (beta is Community
                          ? Mesh.instance.active(beta)
                          : Courier.instance
                                    .last((beta as Trustee).address)
                                    ?.time ??
                                beta.created)
                      .compareTo(
                        (alpha is Community
                            ? Mesh.instance.active(alpha)
                            : Courier.instance
                                      .last((alpha as Trustee).address)
                                      ?.time ??
                                  alpha.created),
                      );
                });

          final entries = <Object>[];
          final levels = <String, int>{};
          void section(String title, List<Object> items, {bool label = true}) {
            if (items.isEmpty) return;
            if (label) {
              entries.add(title);
              levels[title] = items.length;
            }
            entries.addAll(items);
          }

          if (filter == Filter.requests) {
            section('Requests', list.map(Plea.new).toList(), label: false);
          } else if (filter == Filter.blocked) {
            section('Blocked', list.map(Quiet.new).toList(), label: false);
          } else if (filter == Filter.all && query.isEmpty) {
            final requests = [
              for (final item in ordered)
                if (item is Trustee && item.stranger) Plea(item),
            ];
            final spoken = [
              for (final item in ordered)
                if ((item is Community ||
                        (item is Trustee &&
                            Courier.instance.last(item.address) != null)) &&
                    !(item is Trustee && item.stranger))
                  item,
            ];
            final quiet =
                [
                  for (final item in ordered)
                    if (item is Trustee &&
                        !item.stranger &&
                        Courier.instance.last(item.address) == null)
                      Quiet(item),
                ]..sort((alpha, beta) {
                  final left = Courier.instance.online(alpha.trustee.address);
                  if (left != Courier.instance.online(beta.trustee.address)) {
                    return left ? -1 : 1;
                  }
                  return alpha.trustee.label.toLowerCase().compareTo(
                    beta.trustee.label.toLowerCase(),
                  );
                });
            section('Requests', requests);
            section(
              'Conversations',
              spoken,
              label: requests.isNotEmpty || quiet.isNotEmpty,
            );
            section('Trustees', quiet);
          } else {
            entries.addAll(ordered);
          }

          Widget body;
          if (Courier.instance.roster.isEmpty &&
              Mesh.instance.groups().isEmpty) {
            body = Center(
              key: const ValueKey('welcome'),
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(32, 32, 32, 32 + inset),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.asset(
                      'assets/images/chats.png',
                      height: 180,
                      excludeFromSemantics: true,
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'No Conversations Yet',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Add a trustee by their discovery key. Messages travel peer to peer over Tor onion services.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: compose,
                        icon: const AddLinearIcon(),
                        label: const Text('Start New Chat'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          } else if (entries.isEmpty) {
            body = Center(
              key: ValueKey('empty:${filter.name}'),
              child: Padding(
                padding: EdgeInsets.fromLTRB(32, 32, 32, 32 + inset),
                child: Text(
                  search.text.isNotEmpty
                      ? 'No chats match "${search.text}"'
                      : 'Nothing here yet',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            );
          } else {
            body = RefreshIndicator(
              key: ValueKey('list:${filter.name}'),
              onRefresh: () => Future.wait(
                Courier.instance.roster.values
                    .where((item) => item.trusted)
                    .map((item) => Courier.instance.ping(item.address)),
              ),
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.only(bottom: 16 + inset),
                itemCount: entries.length,
                itemBuilder: (context, index) {
                  final entry = entries[index];
                  if (entry is String) {
                    return (Heading(
                      entry,
                      count: levels[entry],
                      padding: EdgeInsets.fromLTRB(
                        16,
                        index == 0 ? 10 : 20,
                        16,
                        6,
                      ),
                    ));
                  }
                  if (entry is Community) {
                    final group = entry;

                    final latest = Mesh.instance.latest(group.id);
                    final count = Mesh.instance.members(group.id).length;
                    return ListTile(
                      key: ValueKey('group:${group.id}'),
                      contentPadding: Palette.row,
                      onTap: () => (Navigator.pushNamed(
                        context,
                        '/dashboard/communities/community/channel',
                        arguments: {
                          'community': group.id,
                          'channel': group.general,
                        },
                      )),
                      leading: Crest(
                        label: group.name,
                        image: group.icon,
                        size: 52,
                      ),
                      title: Text(
                        group.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                latest != null
                                    ? '${Mesh.instance.called(group.id, latest.author)}: ${latest.text}'
                                    : '$count ${count == 1 ? 'member' : 'members'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ),
                            if (latest != null) Since(time: latest.time),
                          ],
                        ),
                      ),
                    );
                  }
                  if (entry is Plea) {
                    final preview =
                        Courier.instance.last(entry.trustee.address)?.preview ??
                        'Wants to message you';
                    final wide =
                        MediaQuery.sizeOf(context).width >=
                        MediaQuery.textScalerOf(context).scale(330);
                    return (ListTile(
                      key: ValueKey('request:${entry.trustee.address}'),
                      contentPadding: Palette.row,
                      onTap: () => Navigator.pushNamed(
                        context,
                        '/dashboard/chats/peer',
                        arguments: {'peer': entry.trustee.address},
                      ),
                      leading: Portrait(
                        address: entry.trustee.address,
                        size: 52,
                        presence: false,
                      ),
                      title: Text(
                        entry.trustee.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text.rich(
                          TextSpan(
                            children: [
                              if (wide)
                                WidgetSpan(
                                  alignment: PlaceholderAlignment.baseline,
                                  baseline: TextBaseline.alphabetic,
                                  child: Text(
                                    Trust.stranger.label,
                                    textScaler: TextScaler.noScaling,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.primary,
                                        ),
                                  ),
                                ),
                              TextSpan(text: wide ? ' · $preview' : preview),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Tooltip(
                            message: 'Accept as Trustee',
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 34),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                shape: const StadiumBorder(),
                                textStyle: Theme.of(
                                  context,
                                ).textTheme.labelLarge,
                              ),
                              onPressed: () => Courier.instance.trust(
                                entry.trustee.address,
                                Trust.trustee,
                              ),
                              child: const Text('Accept'),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Block',
                            visualDensity: VisualDensity.compact,
                            icon: ForbiddenCircleBoldDuotoneIcon(
                              size: 20,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                            onPressed: () => Courier.instance.trust(
                              entry.trustee.address,
                              Trust.blocked,
                            ),
                          ),
                        ],
                      ),
                    ));
                  }
                  if (entry is Quiet) {
                    final trustee = entry.trustee;

                    final presence = Courier.instance.status(trustee.address);
                    final live = Courier.instance.online(trustee.address);
                    final detail = trustee.blocked
                        ? null
                        : live
                        ? (trustee.availability != Availability.available
                              ? trustee.availability.label
                              : 'Online')
                        : presence.seen != null &&
                              trustee.availability != Availability.invisible
                        ? ago(presence.seen!)
                        : null;
                    return ListTile(
                      key: ValueKey('trustee:${trustee.address}'),
                      contentPadding: Palette.row,
                      onTap: () => Navigator.pushNamed(
                        context,
                        trustee.blocked
                            ? '/dashboard/chats/peer/node'
                            : '/dashboard/chats/peer',
                        arguments: {'peer': trustee.address},
                      ),
                      onLongPress: () => Navigator.pushNamed(
                        context,
                        '/dashboard/chats/peer/node',
                        arguments: {'peer': trustee.address},
                      ),
                      leading: AnimatedOpacity(
                        opacity: trustee.blocked ? 0.5 : 1,
                        duration: const Duration(milliseconds: 200),
                        child: Portrait(address: trustee.address, size: 52),
                      ),
                      title: Text(
                        trustee.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        trustee.blocked
                            ? trustee.trust.label
                            : trustee.mood.isNotEmpty
                            ? trustee.mood
                            : 'Say hi',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14),
                      ),
                      trailing: Text(
                        detail ?? '',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    );
                  }
                  final peer = entry as Trustee;
                  final last = Courier.instance.last(peer.address);
                  final unread = Courier.instance.unread(peer.address);
                  final bold = unread > 0;
                  final composing = Courier.instance
                      .status(peer.address)
                      .composing;
                  final fresh = visible.add(peer.address);

                  Widget row = Dismissible(
                    key: ValueKey('swipe:${peer.address}'),
                    dismissThresholds: const {
                      DismissDirection.startToEnd: 0.25,
                      DismissDirection.endToStart: 0.35,
                    },
                    background: Container(
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.only(left: 24),
                      color: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                      child: Swipe(
                        icon: peer.pinned
                            ? const PinBoldDuotoneIcon()
                            : const PinBoldDuotoneIcon(),
                        label: peer.pinned ? 'Unpin' : 'Pin',
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    secondaryBackground: Container(
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 24),
                      color: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                      child: Swipe(
                        icon: peer.archived
                            ? const ArchiveUpBoldDuotoneIcon()
                            : const ArchiveBoldDuotoneIcon(),
                        label: peer.archived ? 'Unarchive' : 'Archive',
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    confirmDismiss: (direction) async {
                      if (direction == DismissDirection.startToEnd) {
                        Courier.instance.amend(peer..pinned = !peer.pinned);
                        return false;
                      }
                      return true;
                    },
                    onDismissed: (_) {
                      peer.archived = !peer.archived;
                      setState(() {});
                      Courier.instance.amend(peer);
                    },
                    child: ListTile(
                      contentPadding: Palette.row,
                      leading: Hero(
                        tag: 'avatar:${peer.address}',
                        child: Portrait(address: peer.address, size: 52),
                      ),
                      title: Row(
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    peer.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (peer.stranger) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    Trust.stranger.label,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.primary,
                                        ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Row(
                          children: [
                            if (last != null && last.mine && !composing) ...[
                              Tick(
                                status: last.status,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 4),
                            ],
                            if (last != null &&
                                last.kind != Kind.text &&
                                !composing) ...[
                              Sign(
                                switch (last.kind) {
                                  Kind.image => const GalleryBoldDuotoneIcon(),
                                  Kind.gif =>
                                    const ClapperboardPlayBoldDuotoneIcon(),
                                  Kind.file => const FileTextBoldDuotoneIcon(),
                                  _ => const UserRoundedBoldDuotoneIcon(),
                                },
                                size: 16,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 4),
                            ],
                            Flexible(
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 200),
                                layoutBuilder: (current, previous) => Stack(
                                  alignment: Alignment.centerLeft,
                                  children: [...previous, ?current],
                                ),
                                child: Text(
                                  composing
                                      ? 'typing…'
                                      : last?.preview ??
                                            (peer.stranger
                                                ? 'Wants to message you'
                                                : 'Say hello'),
                                  key: ValueKey(composing),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(
                                        fontWeight: bold && !composing
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                        color: composing
                                            ? Theme.of(
                                                context,
                                              ).colorScheme.primary
                                            : bold
                                            ? Theme.of(
                                                context,
                                              ).colorScheme.onSurface
                                            : Theme.of(
                                                context,
                                              ).colorScheme.onSurfaceVariant,
                                      ),
                                ),
                              ),
                            ),
                            if (last != null && !composing)
                              Since(time: last.time),
                          ],
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (peer.pinned)
                            PinBoldDuotoneIcon(
                              size: 15,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 200),
                            transitionBuilder: (child, animation) =>
                                ScaleTransition(scale: animation, child: child),
                            child: unread > 0
                                ? Padding(
                                    key: ValueKey(unread),
                                    padding: const EdgeInsets.only(left: 8),
                                    child: Badge(
                                      largeSize: 20,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6.5,
                                      ),
                                      label: Text(
                                        unread > 99 ? '99+' : '$unread',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                      onTap: () => Navigator.pushNamed(
                        context,
                        '/dashboard/chats/peer',
                        arguments: {'peer': peer.address},
                      ),
                      onLongPress: () => Sheets.actions(
                        context,
                        header: ListTile(
                          leading: Portrait(
                            address: peer.address,
                            size: 40,
                            presence: false,
                          ),
                          title: Text(
                            peer.label,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(
                            peer.address,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        items: [
                          Command(
                            icon: peer.pinned
                                ? const PinBoldDuotoneIcon()
                                : const PinBoldDuotoneIcon(),
                            label: peer.pinned ? 'Unpin' : 'Pin to Top',
                            run: () => Courier.instance.amend(
                              peer..pinned = !peer.pinned,
                            ),
                          ),
                          Command(
                            icon: peer.archived
                                ? const ArchiveUpBoldDuotoneIcon()
                                : const ArchiveBoldDuotoneIcon(),
                            label: peer.archived ? 'Unarchive' : 'Archive',
                            run: () => Courier.instance.amend(
                              peer..archived = !peer.archived,
                            ),
                          ),
                          Command(
                            icon: const InfoCircleBoldDuotoneIcon(),
                            label: 'View Profile',
                            run: () => Navigator.pushNamed(
                              context,
                              '/dashboard/chats/peer/node',
                              arguments: {'peer': peer.address},
                            ),
                          ),
                          Command(
                            icon: const ForbiddenCircleBoldDuotoneIcon(),
                            label: 'Block',
                            destructive: true,
                            run: () async {
                              final sure = await Sheets.confirm(
                                context,
                                title: 'Block ${peer.label}?',
                                message:
                                    'Everything from this discovery key is dropped until you unblock it under Blocked.',
                                action: 'Block',
                              );
                              if (sure) {
                                await Courier.instance.trust(
                                  peer.address,
                                  Trust.blocked,
                                );
                              }
                            },
                          ),
                          Command(
                            icon: const BroomBoldDuotoneIcon(),
                            label: 'Clear History',
                            destructive: true,
                            run: () async {
                              if (await Sheets.confirm(
                                context,
                                title: 'Clear History?',
                                message:
                                    'Every message with ${peer.label} will be wiped from this device.',
                                action: 'Clear',
                              )) {
                                await Courier.instance.clear(peer.address);
                              }
                            },
                          ),
                          Command(
                            icon: const TrashBinMinimalisticBoldDuotoneIcon(),
                            label: 'Delete Chat',
                            destructive: true,
                            run: () async {
                              if (await Sheets.confirm(
                                context,
                                title: 'Delete Chat?',
                                message:
                                    'This removes ${peer.label} and the full conversation from this device.',
                              )) {
                                await Courier.instance.remove(peer.address);
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  );

                  if (fresh && !MediaQuery.disableAnimationsOf(context)) {
                    row = TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: Duration(
                        milliseconds: 220 + index.clamp(0, 8) * 30,
                      ),
                      curve: Curves.easeOutCubic,
                      child: row,
                      builder: (context, value, child) => Opacity(
                        opacity: value,
                        child: Transform.translate(
                          offset: Offset(0, 12 * (1 - value)),
                          child: child,
                        ),
                      ),
                    );
                  }
                  return row;
                },
              ),
            );
          }

          final open = Courier.instance.roster.values.where(
            (item) => !item.blocked && !item.archived,
          );
          final pending = {
            Filter.unread: open
                .where((item) => Courier.instance.unread(item.address) > 0)
                .length,
            Filter.requests: open.where((item) => item.stranger).length,
          };

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (Courier.instance.roster.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Seek(
                    controller: search,
                    hint: 'Search trustees or messages…',
                    changed: () => setState(() {}),
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 2, 8, 8),
                  child: Row(
                    children: [
                      for (final item in [
                        Filter.all,
                        Filter.unread,
                        Filter.requests,
                        Filter.groups,
                        Filter.pinned,
                        Filter.archived,
                        Filter.blocked,
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 6.0),
                          child: FilterChip(
                            label: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(item.label),
                                if ((pending[item] ?? 0) > 0) ...[
                                  const SizedBox(width: 5),
                                  Opacity(
                                    opacity: 0.6,
                                    child: Text('${pending[item]}'),
                                  ),
                                ],
                              ],
                            ),
                            selected: filter == item,
                            labelStyle: TextStyle(
                              color: filter == item
                                  ? Theme.of(context).colorScheme.onPrimary
                                  : Theme.of(context).colorScheme.onSurface,
                            ),
                            onSelected: (_) => setState(() => filter = item),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  child: body,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class Tick extends StatelessWidget {
  final Status status;
  final Color color;
  final Color? highlight;
  final double size;

  const Tick({
    super.key,
    required this.status,
    required this.color,
    this.highlight,
    this.size = 16,
  });

  @override
  Widget build(BuildContext context) {
    final (Widget icon, Color tone) = switch (status) {
      Status.sending => (const ClockCircleLinearIcon(), color),
      Status.sent => (const CheckLinearIcon(), color),
      Status.delivered => (const CheckReadLinearIcon(), color),
      Status.read => (
        const CheckReadLinearIcon(),
        highlight ?? Theme.of(context).colorScheme.secondary,
      ),
    };
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      transitionBuilder: (child, animation) =>
          ScaleTransition(scale: animation, child: child),
      child: Sign(
        icon,
        key: ValueKey(status),
        size: status == Status.sending ? size - 3 : size,
        color: tone,
      ),
    );
  }
}

class Swipe extends StatelessWidget {
  final Widget icon;
  final String label;
  final Color color;

  const Swipe({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Sign(icon, color: color),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class Plea {
  final Trustee trustee;

  const Plea(this.trustee);
}

class Quiet {
  final Trustee trustee;

  const Quiet(this.trustee);
}
