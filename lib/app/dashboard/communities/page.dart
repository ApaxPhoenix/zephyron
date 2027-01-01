import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/bell_off.dart';
import 'package:flutter_solar_icons/bold_duotone/compass.dart';
import 'package:flutter_solar_icons/bold_duotone/planet_3.dart';
import 'package:flutter_solar_icons/bold_duotone/podcast.dart';
import 'package:flutter_solar_icons/bold_duotone/user_rounded.dart';
import 'package:flutter_solar_icons/bold_duotone/volume_loud.dart';
import 'package:flutter_solar_icons/linear/add.dart';
import 'package:zephyron/models/community/enums.dart';
import 'package:zephyron/models/community/community.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/transport/mesh.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/widgets/person/avatar.dart';
import 'package:zephyron/widgets/person/beacon.dart';
import 'package:zephyron/widgets/frame/section.dart';

class Communities extends StatefulWidget {
  const Communities({super.key});

  @override
  State<Communities> createState() => _Communities();
}

class _Communities extends State<Communities> {
  final TextEditingController search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: Masthead(
        'Communities',
        actions: [
          IconButton(
            style: Palette.round(Theme.of(context).colorScheme),
            icon: const CompassBoldDuotoneIcon(),
            tooltip: 'Discover',
            onPressed: () => Navigator.pushNamed(
              context,
              '/dashboard/communities/discover',
              arguments: {'shelf': Shelf.community},
            ),
          ),
          IconButton(
            style: Palette.round(Theme.of(context).colorScheme),
            icon: const AddLinearIcon(),
            tooltip: 'Create Community',
            onPressed: () =>
                Navigator.pushNamed(context, '/dashboard/communities/create'),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([Mesh.instance, Courier.instance]),
        builder: (context, _) {
          final query = search.text.trim().toLowerCase();
          final all = Mesh.instance.sort();
          final visible = all
              .where(
                (item) =>
                    query.isEmpty ||
                    item.name.toLowerCase().contains(query) ||
                    item.about.toLowerCase().contains(query),
              )
              .toList();
          final pinned = visible.where((item) => item.pinned).toList();
          final remaining = visible.where((item) => !item.pinned).toList();

          final children = <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Seek(
                controller: search,
                hint: 'Search communities…',
                changed: () => setState(() {}),
              ),
            ),
          ];

          if (all.isEmpty) {
            children.add(
              Padding(
                padding: const EdgeInsets.fromLTRB(32, 32, 32, 32),
                child: Column(
                  children: [
                    Image.asset(
                      'assets/images/communities.png',
                      height: 180,
                      excludeFromSemantics: true,
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'No Communities Yet',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Start one for your people, join from an invitation a trustee sends you, or find an open one in Discover. Nobody owns a community; members keep it alive for each other.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 24),
                    ElevatedButton.icon(
                      onPressed: () => Navigator.pushNamed(
                        this.context,
                        '/dashboard/communities/create',
                      ),
                      icon: const AddLinearIcon(),
                      label: const Text('Create a Community'),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: () => Navigator.pushNamed(
                        context,
                        '/dashboard/communities/discover',
                        arguments: {'shelf': Shelf.community},
                      ),
                      icon: const Planet3BoldDuotoneIcon(),
                      label: const Text('Discover Communities'),
                    ),
                  ],
                ),
              ),
            );
          } else if (visible.isEmpty) {
            children.add(
              Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'No communities match "${search.text}"',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            );
          } else {
            const padding = EdgeInsets.fromLTRB(16, 18, 16, 6);
            Widget row(Community community) {
              final latest = Mesh.instance.latest(community.id);
              final count = Mesh.instance.members(community.id).length;
              return ListTile(
                key: ValueKey(community.id),
                contentPadding: Palette.row,
                onTap: () => Navigator.pushNamed(
                  context,
                  '/dashboard/communities/community',
                  arguments: {'community': community.id},
                ),
                leading: Crest(
                  label: community.name,
                  image: community.icon,
                  size: 52,
                ),
                title: Text(
                  community.name,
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
                              ? '${Mesh.instance.called(community.id, latest.author)}: ${latest.text}'
                              : community.about.isNotEmpty
                              ? community.about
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
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (community.muted) ...[
                      BellOffBoldDuotoneIcon(
                        size: 16,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                    ],
                    UserRoundedBoldDuotoneIcon(
                      size: 16,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 2),
                    Text(
                      '$count',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              );
            }

            if (pinned.isNotEmpty) {
              children
                ..add(Heading('Pinned', count: pinned.length, padding: padding))
                ..addAll(pinned.map(row));
            }
            if (remaining.isNotEmpty) {
              children
                ..add(
                  Heading(
                    pinned.isEmpty ? 'Your Communities' : 'Everything Else',
                    count: remaining.length,
                    padding: padding,
                  ),
                )
                ..addAll(remaining.map(row));
            }
            children.add(const SizedBox(height: 24));
          }

          return ListView(
            padding: EdgeInsets.only(
              bottom: MediaQuery.paddingOf(context).bottom,
            ),
            children: children,
          );
        },
      ),
    );
  }
}

class Mark extends StatelessWidget {
  final Space kind;
  final Color? color;

  const Mark({super.key, required this.kind, this.color});

  @override
  Widget build(BuildContext context) {
    final tone = color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    final mark = switch (kind) {
      Space.text => Text(
        '#',
        style: TextStyle(
          color: tone,
          fontSize: 22,
          fontWeight: FontWeight.w500,
        ),
      ),
      Space.podcast => PodcastBoldDuotoneIcon(color: tone, size: 22),
      Space.voice => VolumeLoudBoldDuotoneIcon(color: tone, size: 22),
    };
    return SizedBox(height: 24, child: Center(child: mark));
  }
}
