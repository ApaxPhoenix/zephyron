import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/cpu_bolt.dart';
import 'package:flutter_solar_icons/bold_duotone/arrow_up.dart';
import 'package:flutter_solar_icons/bold_duotone/station.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/models/person/enums.dart';
import 'package:zephyron/models/place/enums.dart';
import 'package:zephyron/services/transport/lora.dart';
import 'package:zephyron/widgets/chat/stamp.dart';
import 'package:zephyron/widgets/frame/section.dart';
import 'package:zephyron/widgets/person/avatar.dart';

class Grid extends StatefulWidget {
  const Grid({super.key});

  @override
  State<Grid> createState() => _Grid();
}

class _Grid extends State<Grid> {
  final TextEditingController draft = TextEditingController();

  @override
  void initState() {
    super.initState();
    Lora.instance.start();
  }

  @override
  void dispose() {
    draft.dispose();
    super.dispose();
  }

  Future<void> send() async {
    final text = draft.text;
    if (text.trim().isEmpty || !Lora.instance.online) return;
    draft.clear();
    setState(() {});
    if (!await Lora.instance.send(text) && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Not sent. Keep it short and check the module.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('LoRa Grid')),
      body: ListenableBuilder(
        listenable: Lora.instance,
        builder: (context, _) {
          final lora = Lora.instance;
          return Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  children: [
                    Group(
                      children: [
                        ListTile(
                          onTap: () => Navigator.pushNamed(
                            context,
                            '/dashboard/relays/grid/node',
                          ),
                          leading: const CpuBoltBoldDuotoneIcon(),
                          title: const Text('This Device'),
                          subtitle: Text(
                            lora.online
                                ? 'Online · Node ${lora.id.substring(4)}'
                                : lora.linked
                                ? 'Offline · module not answering'
                                : 'Offline · no link to the module',
                          ),
                          trailing: Icon(
                            Icons.circle,
                            size: 10,
                            color: Avatar.tone(
                              lora.online
                                  ? Availability.available
                                  : Availability.invisible,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Heading('Nearby', count: lora.stations.length),
                    if (lora.stations.isEmpty)
                      const Vacant(
                        icon: StationBoldDuotoneIcon(),
                        text: 'Nobody heard yet.',
                      )
                    else
                      Group(
                        children: [
                          for (final station in lora.stations.values)
                            ListTile(
                              onTap: () => Navigator.pushNamed(
                                context,
                                '/dashboard/relays/grid/node',
                                arguments: {'station': station.id},
                              ),
                              leading: const StationBoldDuotoneIcon(),
                              title: Text('Node ${station.id.substring(4)}'),
                              subtitle: Text(
                                '${switch (station.presence) {
                                  Presence.online => 'Online',
                                  Presence.sleep => 'Sleeping',
                                  Presence.offline => 'Offline',
                                }} · heard ${ago(station.seen)}',
                              ),
                              trailing: Icon(
                                Icons.circle,
                                size: 10,
                                color: Avatar.tone(switch (station.presence) {
                                  Presence.online => Availability.available,
                                  Presence.sleep => Availability.away,
                                  Presence.offline => Availability.invisible,
                                }),
                              ),
                            ),
                        ],
                      ),
                    const Heading(
                      'Messages',
                      description:
                          'Sent in the clear over radio. Anyone nearby can read them.',
                    ),
                    for (final post in lora.posts)
                      Align(
                        alignment: post.mine
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          constraints: const BoxConstraints(maxWidth: 280),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(Palette.block),
                            gradient: post.mine ? Palette.tide : null,
                            color: Theme.of(
                              context,
                            ).colorScheme.surfaceContainer,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                post.text,
                                style: TextStyle(
                                  color: post.mine ? Palette.white : null,
                                ),
                              ),
                              Text(
                                post.failed
                                    ? 'Not sent'
                                    : '${post.mine ? 'You' : 'Node ${post.origin.substring(4)}'} · ${brief(post.time)}',
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color: post.mine ? Palette.white : null,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: draft,
                          enabled: lora.online,
                          maxLength: Lora.limit,
                          textInputAction: TextInputAction.send,
                          decoration: Palette.field(
                            context,
                            'Message the grid',
                          ),
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (_) => send(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: 'Send',
                        style: Palette.solid(Theme.of(context).colorScheme),
                        onPressed: lora.online && draft.text.trim().isNotEmpty
                            ? send
                            : null,
                        icon: const ArrowUpBoldDuotoneIcon(),
                      ),
                    ],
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
