import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/bell_off.dart';
import 'package:flutter_solar_icons/bold_duotone/bell_ring.dart';
import 'package:flutter_solar_icons/bold_duotone/gavel.dart';
import 'package:flutter_solar_icons/bold_duotone/logout_2.dart';
import 'package:flutter_solar_icons/bold_duotone/menu_dots.dart';
import 'package:flutter_solar_icons/bold_duotone/pen_2.dart';
import 'package:flutter_solar_icons/bold_duotone/pin.dart';
import 'package:flutter_solar_icons/bold_duotone/planet_3.dart';
import 'package:flutter_solar_icons/bold_duotone/undo_left_round.dart';
import 'package:flutter_solar_icons/bold_duotone/user_block_rounded.dart';
import 'package:flutter_solar_icons/bold_duotone/user_plus_rounded.dart';
import 'package:flutter_solar_icons/bold_duotone/user_search.dart';
import 'package:flutter_solar_icons/linear/add.dart';
import 'package:flutter_solar_icons/linear/hashtag.dart';
import 'package:zephyron/app/dashboard/communities/page.dart';
import 'package:zephyron/models/community/enums.dart';
import 'package:zephyron/models/community/community.dart';
import 'package:zephyron/services/transport/catalog.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/transport/mesh.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/widgets/person/avatar.dart';
import 'package:zephyron/widgets/frame/section.dart';
import 'package:zephyron/widgets/frame/sheet.dart';
import 'package:zephyron/widgets/chat/stamp.dart';

class Hub extends StatefulWidget {
  final String? id;

  const Hub({super.key, this.id});

  @override
  State<Hub> createState() => _Hub();
}

class _Hub extends State<Hub> {
  final TextEditingController search = TextEditingController();
  int page = 0;

  static const int crowd = 8;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> invite(Community community) async {
    final trustees =
        Courier.instance.roster.values
            .where((item) => item.trusted)
            .where((item) => !Mesh.instance.member(community.id, item.address))
            .toList()
          ..sort((alpha, beta) => alpha.label.compareTo(beta.label));
    if (trustees.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Every trustee is already here, or you have none yet.'),
        ),
      );
      return;
    }
    final chosen = await Sheets.pick<String>(
      context,
      title: 'Invite a Trustee',
      subtitle:
          'They get the invitation in your chat, end-to-end encrypted. Anyone you invite can invite others.',
      current: '',
      options: [
        for (final trustee in trustees)
          Choice(
            value: trustee.address,
            label: trustee.label,
            leading: Portrait(
              address: trustee.address,
              size: 28,
              presence: false,
            ),
          ),
      ],
    );
    if (chosen == null) return;
    await Mesh.instance.invite(community, chosen);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Invitation sent to ${Courier.instance.roster[chosen]?.label}.',
        ),
      ),
    );
  }

  Future<void> add(Community community) async {
    final field = TextEditingController();
    var kind = Space.text;
    final name = await showDialog<String>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, refresh) => AlertDialog(
          title: const Text('New Channel'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  for (final option in Space.values) ...[
                    if (option != Space.values.first) const SizedBox(width: 8),
                    Expanded(
                      child: Material(
                        color: option == kind
                            ? Theme.of(dialog).colorScheme.primary
                            : Theme.of(dialog).colorScheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(Palette.corner),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => refresh(() => kind = option),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Column(
                              children: [
                                Mark(
                                  kind: option,
                                  color: option == kind
                                      ? Theme.of(dialog).colorScheme.onPrimary
                                      : null,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  option.label,
                                  style: Theme.of(dialog).textTheme.labelMedium
                                      ?.copyWith(
                                        color: option == kind
                                            ? Theme.of(
                                                dialog,
                                              ).colorScheme.onPrimary
                                            : null,
                                      ),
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
              const SizedBox(height: 16),
              TextField(
                controller: field,
                autofocus: true,
                maxLength: 32,
                decoration: InputDecoration(
                  hintText: switch (kind) {
                    Space.text => 'announcements',
                    Space.podcast => 'weekly-show',
                    Space.voice => 'lounge',
                  },
                  prefixText: kind == Space.text ? '# ' : null,
                ),
                onSubmitted: (value) => Navigator.pop(dialog, value),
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
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    field.dispose();
    if (name == null || name.trim().isEmpty) return;
    final room = await Mesh.instance.channel(community, name, kind);
    if (!mounted) return;
    Navigator.pushNamed(
      context,
      '/dashboard/communities/community/channel',
      arguments: {'community': community.id, 'channel': room.id},
    );
  }

  Future<void> ballot(Community community, Member member) async {
    final self = Courier.instance.self?.address;
    if (member.address == self) return;
    final name = Mesh.instance.called(community.id, member.address);
    final value =
        Mesh.instance.ballots(community.id)[member.address]?.contains(self) ??
        false;
    final needed = Mesh.instance.needed(community.id, member.address);
    await Sheets.actions(
      context,
      header: ListTile(
        title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(
          'Removed once $needed ${needed == 1 ? 'member agrees' : 'members agree'}, more than half of everyone else',
        ),
      ),
      items: [
        if (value)
          Command(
            icon: const UndoLeftRoundBoldDuotoneIcon(),
            label: 'Withdraw My Vote',
            run: () =>
                Mesh.instance.vote(community, member.address, revoke: true),
          )
        else
          Command(
            icon: const GavelBoldDuotoneIcon(),
            label: 'Vote to Remove',
            destructive: true,
            run: () async {
              final sure = await Sheets.confirm(
                context,
                title: 'Vote to remove $name?',
                message:
                    'Everyone in the community can see this vote. If more than half of the other members agree, $name is removed and the community moves to a new key they never get.',
                action: 'Vote',
              );
              if (sure) await Mesh.instance.vote(community, member.address);
            },
          ),
      ],
    );
  }

  Future<void> list(Community community, bool on) async {
    final messenger = ScaffoldMessenger.of(context);
    if (on) {
      final self = Courier.instance.self?.address;
      if (Mesh.instance.communities.values
              .where((item) => item.listed && item.founder == self)
              .length >=
          Catalog.share) {
        messenger.showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text(
              'You can list up to ${Catalog.share} communities at a time.',
            ),
          ),
        );
        return;
      }
      final sure = await Sheets.confirm(
        context,
        title: 'List ${community.name}?',
        message:
            'Anyone the listing reaches can join and read everything in it, history included. Removing someone by vote still works.',
        action: 'List',
      );
      if (!sure) return;
    }
    await Mesh.instance.update(community..listed = on);
    await Catalog.instance.update();
  }

  Future<void> more(Community community) async {
    await Sheets.actions(
      context,
      header: ListTile(
        leading: Crest(label: community.name, image: community.icon, size: 40),
        title: Text(
          community.name,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text('${Mesh.instance.members(community.id).length} members'),
      ),
      items: [
        Command(
          icon: const Pen2BoldDuotoneIcon(),
          label: 'Edit Community',
          run: () => Navigator.pushNamed(
            context,
            '/dashboard/communities/create',
            arguments: {'community': community.id},
          ),
        ),
        Command(
          icon: community.pinned
              ? const PinBoldDuotoneIcon()
              : const PinBoldDuotoneIcon(),
          label: community.pinned ? 'Unpin' : 'Pin to Top',
          run: () =>
              Mesh.instance.update(community..pinned = !community.pinned),
        ),
        Command(
          icon: community.muted
              ? const BellRingBoldDuotoneIcon()
              : const BellOffBoldDuotoneIcon(),
          label: community.muted ? 'Unmute' : 'Mute',
          run: () => Mesh.instance.update(community..muted = !community.muted),
        ),
        Command(
          icon: const Logout2BoldDuotoneIcon(),
          label: 'Leave Community',
          destructive: true,
          run: () async {
            final navigator = Navigator.of(context);
            final sure = await Sheets.confirm(
              context,
              title: 'Leave ${community.name}?',
              message:
                  'Its key and every post are wiped from this phone. You need a new invitation to come back.',
              action: 'Leave',
            );
            if (!sure) return;
            await Mesh.instance.leave(community.id);
            navigator.pop();
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        Mesh.instance,
        Courier.instance,
        Catalog.instance,
      ]),
      builder: (context, _) {
        final community = Mesh.instance.communities[widget.id];
        if (community == null) {
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: Text(
                'You are no longer in this community.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          );
        }

        final query = search.text.trim().toLowerCase();
        final rooms = Mesh.instance
            .rooms(community.id)
            .where((room) => query.isEmpty || room.name.contains(query))
            .toList();
        final members = Mesh.instance.members(community.id);
        final peers = members
            .where(
              (member) =>
                  query.isEmpty ||
                  Mesh.instance
                      .called(community.id, member.address)
                      .toLowerCase()
                      .contains(query),
            )
            .toList();
        final pages = Pager.count(peers.length, crowd);
        final current = page.clamp(0, pages - 1);

        return Scaffold(
          appBar: AppBar(
            actions: [
              IconButton(
                tooltip: 'More',
                style: Palette.round(Theme.of(context).colorScheme),
                icon: const MenuDotsBoldDuotoneIcon(),
                onPressed: () => more(community),
              ),
            ],
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              32 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              Figure(
                banner: community.banner,
                size: 88,
                curve: 26,
                child: Crest(
                  label: community.name,
                  image: community.icon,
                  size: 88,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                community.name,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                [
                  for (final (count, label) in [
                    (members.length, 'Member'),
                    (Mesh.instance.rooms(community.id).length, 'Channel'),
                  ])
                    '$count ${count == 1 ? label : '${label}s'}',
                ].join(' · '),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (community.about.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  community.about,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => invite(community),
                      icon: const UserPlusRoundedBoldDuotoneIcon(size: 19),
                      label: const Text('Invite'),
                    ),
                  ),
                  if (!community.group) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => add(community),
                        icon: const AddLinearIcon(size: 19),
                        label: const Text('Channel'),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 16),
              Seek(
                controller: search,
                hint: 'Search channels and members…',
                changed: () => setState(() => page = 0),
              ),
              if (!community.group) ...[
                Heading('Channels', count: rooms.length),
                if (rooms.isEmpty)
                  const Vacant(
                    icon: HashtagLinearIcon(),
                    text: 'No channels match.',
                  )
                else
                  Group(
                    children: rooms.map((room) {
                      final last = Mesh.instance
                          .messages(community.id, room.id)
                          .lastOrNull;
                      return ListTile(
                        onTap: () => Navigator.pushNamed(
                          context,
                          '/dashboard/communities/community/channel',
                          arguments: {
                            'community': community.id,
                            'channel': room.id,
                          },
                        ),
                        leading: SizedBox(
                          width: 24,
                          child: Center(child: Mark(kind: room.kind)),
                        ),
                        title: Text(room.name),
                        subtitle: Text(
                          last == null
                              ? 'No messages yet'
                              : '${Mesh.instance.called(community.id, last.author)}: ${last.text}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: last == null
                            ? null
                            : Text(
                                brief(last.time),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                      );
                    }).toList(),
                  ),
              ],
              Heading(
                'Members',
                count: peers.length,
                description:
                    'Listed by when they joined. Nobody here outranks anyone else; press and hold someone to vote on removing them.',
              ),
              if (peers.isEmpty)
                const Vacant(
                  icon: UserSearchBoldDuotoneIcon(),
                  text: 'No members match.',
                )
              else
                Group(
                  children: Pager.slice(peers, current, crowd).map((
                    Member member,
                  ) {
                    final order = members.indexOf(member) + 1;
                    final trustee = Courier.instance.roster[member.address];
                    final yourself =
                        member.address == Courier.instance.self?.address;
                    final against =
                        Mesh.instance
                            .ballots(community.id)[member.address]
                            ?.length ??
                        0;
                    return ListTile(
                      onTap: trustee == null || yourself
                          ? null
                          : () => Navigator.pushNamed(
                              context,
                              '/dashboard/chats/peer/node',
                              arguments: {'peer': member.address},
                            ),
                      onLongPress: yourself
                          ? null
                          : () => ballot(community, member),
                      leading: trustee != null
                          ? Portrait(address: member.address, size: 40)
                          : Avatar(
                              label: Mesh.instance.called(
                                community.id,
                                member.address,
                              ),
                              image: yourself
                                  ? Courier.instance.me.avatar
                                  : member.avatar,
                              size: 40,
                            ),
                      title: Text(
                        yourself
                            ? '${Mesh.instance.called(community.id, member.address)} (you)'
                            : Mesh.instance.called(
                                community.id,
                                member.address,
                              ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: against > 0
                          ? Text(
                              '$against of ${Mesh.instance.needed(community.id, member.address)} votes to remove',
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            )
                          : Text(
                              member.address == community.founder
                                  ? 'Started this community'
                                  : 'Joined ${brief(member.since)}',
                            ),
                      trailing: Text(
                        '#$order',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              if (pages > 1)
                Pager(
                  page: current,
                  pages: pages,
                  turn: (next) => setState(() => page = next),
                ),
              if (!community.group &&
                  community.founder == Courier.instance.self?.address) ...[
                const Heading(
                  'Discover',
                  description:
                      'A listed community can be found and joined by anyone the listing reaches.',
                ),
                Group(
                  children: [
                    SwitchListTile(
                      secondary: const Planet3BoldDuotoneIcon(),
                      title: const Text('List in Discover'),
                      subtitle: Text(
                        community.listed
                            ? 'Listed. This phone renews it every few days'
                            : 'Off. Only people you invite can join',
                      ),
                      value: community.listed,
                      onChanged: (on) => list(community, on),
                    ),
                  ],
                ),
              ] else if (!community.group &&
                  Catalog.instance.listing(community) != null) ...[
                const Heading('Discover'),
                const Group(
                  children: [
                    ListTile(
                      leading: Planet3BoldDuotoneIcon(),
                      title: Text('Listed in Discover'),
                      subtitle: Text(
                        'Its founder lists it, so anyone can find and join it',
                      ),
                    ),
                  ],
                ),
              ],
              if (Mesh.instance.removed(community.id).isNotEmpty) ...[
                Heading(
                  'Removed by Vote',
                  count: Mesh.instance.removed(community.id).length,
                  description:
                      'They no longer receive anything, and the community key changed after they left.',
                ),
                Group(
                  children: [
                    for (final entry
                        in Mesh.instance.removed(community.id).entries)
                      ListTile(
                        leading: UserBlockRoundedBoldDuotoneIcon(
                          color: Theme.of(context).colorScheme.error,
                        ),
                        title: Text(
                          Mesh.instance.called(community.id, entry.key),
                        ),
                        subtitle: Text('Removed ${brief(entry.value)}'),
                      ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
