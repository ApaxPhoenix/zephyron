import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/eye_closed.dart';
import 'package:flutter_solar_icons/bold_duotone/magnifier_x.dart';
import 'package:flutter_solar_icons/bold_duotone/planet_3.dart';
import 'package:flutter_solar_icons/bold_duotone/user_search.dart';
import 'package:zephyron/models/community/enums.dart';
import 'package:zephyron/models/community/listing.dart';
import 'package:zephyron/models/person/profile.dart';
import 'package:zephyron/services/transport/catalog.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/transport/mesh.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/widgets/person/avatar.dart';
import 'package:zephyron/widgets/frame/section.dart';
import 'package:zephyron/widgets/frame/sheet.dart';
import 'package:zephyron/widgets/chat/stamp.dart';

class Discover extends StatefulWidget {
  final Shelf shelf;

  const Discover({super.key, this.shelf = Shelf.community});

  @override
  State<Discover> createState() => _Discover();
}

class _Discover extends State<Discover> with SingleTickerProviderStateMixin {
  late final TabController tabs = TabController(
    length: 2,
    vsync: this,
    initialIndex: widget.shelf == Shelf.person ? 1 : 0,
  );
  final TextEditingController search = TextEditingController();

  @override
  void dispose() {
    tabs.dispose();
    search.dispose();
    super.dispose();
  }

  String label(Listing listing) =>
      listing.name.isNotEmpty ? listing.name : listing.subject.substring(0, 10);

  Future<void> detail(Listing listing) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final community = listing.shelf == Shelf.community;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) {
        var busy = false;
        return StatefulBuilder(
          builder: (sheet, refresh) {
            final joined = Mesh.instance.communities[listing.subject];
            final trustee =
                Courier.instance.roster[listing.author]?.trusted == true;

            final detail = community
                ? '${listing.members} ${listing.members == 1 ? 'member' : 'members'} when listed · Founded by ${Courier.instance.roster[listing.author]?.label ?? listing.author.substring(0, 10)}'
                : listing.author;
            final note = community
                ? joined != null
                      ? 'You are a member.'
                      : 'Joining takes a few seconds of work on this phone, which keeps bots out. Members will see your name and picture.'
                : trustee
                ? 'Already one of your trustees.'
                : 'Adding them makes them your trustee: they can message you and see your profile, and they get a request to add you back.';
            final action = community
                ? joined != null
                      ? 'Open'
                      : 'Join'
                : trustee
                ? 'Message'
                : 'Add as Trustee';

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Sheets.handle(sheet),
                    const SizedBox(height: 8),
                    community
                        ? Crest(
                            label: listing.name,
                            image: listing.image,
                            size: 72,
                          )
                        : Avatar(
                            label: label(listing),
                            image: listing.image,
                            size: 72,
                          ),
                    const SizedBox(height: 14),
                    Text(
                      label(listing),
                      textAlign: TextAlign.center,
                      style: Theme.of(sheet).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (listing.about.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        listing.about,
                        textAlign: TextAlign.center,
                        style: Theme.of(sheet).textTheme.bodyMedium,
                      ),
                    ],
                    const SizedBox(height: 10),
                    Text(
                      detail,
                      textAlign: TextAlign.center,
                      style: Theme.of(sheet).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontFamily: community ? null : 'monospace',
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Listed ${brief(listing.time)}',
                      style: Theme.of(sheet).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      note,
                      textAlign: TextAlign.center,
                      style: Theme.of(sheet).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      onPressed: busy
                          ? null
                          : () async {
                              if (community) {
                                if (joined == null) {
                                  refresh(() => busy = true);
                                  final created = await Catalog.instance.join(
                                    listing,
                                  );
                                  if (!sheet.mounted) return;
                                  Navigator.pop(sheet);
                                  if (created == null) return;
                                  navigator.pushNamed(
                                    '/dashboard/communities/community',
                                    arguments: {'community': created.id},
                                  );
                                } else {
                                  Navigator.pop(sheet);
                                  navigator.pushNamed(
                                    '/dashboard/communities/community',
                                    arguments: {'community': joined.id},
                                  );
                                }
                                return;
                              }
                              if (!trustee) {
                                await Courier.instance.add(
                                  listing.author,
                                  listing.name,
                                );
                                messenger.showSnackBar(
                                  SnackBar(
                                    behavior: SnackBarBehavior.floating,
                                    content: Text(
                                      '${label(listing)} is now a trustee',
                                    ),
                                  ),
                                );
                              }
                              if (!sheet.mounted) return;
                              Navigator.pop(sheet);
                              navigator.pushNamed(
                                '/dashboard/chats/peer',
                                arguments: {
                                  'peer': listing.author,
                                  'name': label(listing),
                                },
                              );
                            },
                      child: busy
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(action),
                    ),
                    const SizedBox(height: 4),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        minimumSize: const Size.fromHeight(44),
                        foregroundColor: Theme.of(
                          context,
                        ).colorScheme.onSurfaceVariant,
                      ),
                      onPressed: busy
                          ? null
                          : () {
                              Catalog.instance.close(listing);
                              Navigator.pop(sheet);
                            },
                      icon: const EyeClosedBoldDuotoneIcon(size: 18),
                      label: const Text('Hide and Stop Passing Along'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget shelf(Shelf which) {
    final query = search.text.trim().toLowerCase();
    final all = Catalog.instance.list(which);
    final visible = all
        .where(
          (item) =>
              query.isEmpty ||
              item.name.toLowerCase().contains(query) ||
              item.about.toLowerCase().contains(query),
        )
        .toList();
    final peers = which == Shelf.person;

    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        32 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Seek(
          controller: search,
          hint: peers ? 'Search people…' : 'Search communities…',
          changed: () => setState(() {}),
        ),
        Heading(
          peers ? 'Listed People' : 'Listed Communities',
          count: visible.length,
          description: peers
              ? 'People who asked to be found. Their listings reach you through your trustees\' phones.'
              : 'Communities their founders opened to anyone. What is said in them is effectively public.',
        ),
        if (all.isEmpty)
          Vacant(
            icon: peers
                ? const UserSearchBoldDuotoneIcon()
                : const Planet3BoldDuotoneIcon(),
            image: 'discover',
            text:
                'Nothing listed has reached this phone yet. Listings travel between trustees\' phones, so more turn up as your trustees connect.',
          )
        else if (visible.isEmpty)
          Vacant(
            icon: const MagnifierXBoldDuotoneIcon(),
            text: 'Nothing matches "${search.text}".',
          )
        else
          Group(
            children: visible.map((Listing listing) {
              final community = listing.shelf == Shelf.community;
              final known = community
                  ? Mesh.instance.communities.containsKey(listing.subject)
                  : Courier.instance.roster[listing.author]?.trusted == true;
              return ListTile(
                key: ValueKey(listing.id),
                onTap: () => detail(listing),
                leading: community
                    ? Crest(label: listing.name, image: listing.image)
                    : Avatar(label: label(listing), image: listing.image),
                title: Text(
                  label(listing),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  listing.about.isNotEmpty
                      ? listing.about
                      : community
                      ? '${listing.members} ${listing.members == 1 ? 'member' : 'members'}'
                      : listing.author.substring(0, 16),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: known
                    ? Text(
                        community ? 'Joined' : 'Trustee',
                        style: Theme.of(context).textTheme.bodySmall,
                      )
                    : const Onward(),
              );
            }).toList(),
          ),
        const SizedBox(height: 20),
        if (peers)
          Group(
            children: [
              SwitchListTile(
                secondary: const Planet3BoldDuotoneIcon(),
                title: const Text('List Me Here'),
                subtitle: const Text(
                  'Anyone the listing reaches sees your name, bio, picture and discovery key',
                ),
                value: Courier.instance.preferences.listed,
                onChanged: (value) {
                  final next = Preferences.fromJson(
                    Courier.instance.preferences.toJson(),
                  )..listed = value;
                  Courier.instance.configure(next);
                },
              ),
            ],
          )
        else
          Text(
            'Founders can list a community from its page.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Discover'),
        bottom: TabBar(
          controller: tabs,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          indicatorPadding: Palette.tab,
          onTap: (_) => setState(() {}),
          tabs: const [
            Tab(text: 'Communities'),
            Tab(text: 'People'),
          ],
        ),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([
          Catalog.instance,
          Mesh.instance,
          Courier.instance,
        ]),
        builder: (context, _) => TabBarView(
          controller: tabs,
          children: [shelf(Shelf.community), shelf(Shelf.person)],
        ),
      ),
    );
  }
}
