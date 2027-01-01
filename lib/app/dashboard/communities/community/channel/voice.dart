import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/end_call_rounded.dart';
import 'package:flutter_solar_icons/bold_duotone/headphones_round_sound.dart';
import 'package:flutter_solar_icons/bold_duotone/microphone.dart';
import 'package:flutter_solar_icons/bold_duotone/microphone_off.dart';
import 'package:flutter_solar_icons/bold_duotone/test_tube.dart';
import 'package:zephyron/app/dashboard/communities/page.dart';
import 'package:zephyron/models/community/enums.dart';
import 'package:zephyron/models/community/community.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/transport/mesh.dart';
import 'package:zephyron/services/media/stage.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/widgets/person/avatar.dart';
import 'package:zephyron/widgets/form/consent.dart';
import 'package:zephyron/widgets/frame/sign.dart';
import 'package:zephyron/widgets/frame/plate.dart';

class Voice extends StatefulWidget {
  final Community community;
  final Room room;

  final bool call;

  const Voice({
    super.key,
    required this.community,
    required this.room,
    this.call = false,
  });

  static Room lobby(Community group) => Room(
    id: group.general,
    community: group.id,
    name: group.name,
    kind: Space.voice,
    author: group.founder,
    created: group.created,
  );

  static Future<void> show(BuildContext context, Community group) =>
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) =>
              Voice(community: group, room: lobby(group), call: true),
        ),
      );

  @override
  State<Voice> createState() => _Voice();
}

class _Voice extends State<Voice> {
  bool joining = false;

  bool get here => Stage.instance.room == widget.room.id;

  @override
  void initState() {
    super.initState();
    if (widget.call && !here) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) join();
      });
    }
  }

  @override
  void dispose() {
    if (here) Stage.instance.leave();
    super.dispose();
  }

  Future<void> join() async {
    if (!await Consent.microphone.fetch(context) || !mounted) return;
    setState(() => joining = true);
    try {
      if (!(await Stage.instance.join(widget.community, widget.room.id)) &&
          mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'This room is full. Voice rooms hold six people so Tor can keep up.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => joining = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: AppBar(
        titleSpacing: 8,
        centerTitle: false,
        title: Plate(
          face: widget.call
              ? Crest(
                  label: widget.community.name,
                  image: widget.community.icon,
                  size: 34,
                )
              : SizedBox.square(
                  dimension: 34,
                  child: Center(
                    child: Mark(
                      kind: Space.voice,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
          name: widget.room.name,
          caption: widget.call ? 'Group call' : widget.community.name,
        ),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([Stage.instance, Courier.instance]),
        builder: (context, _) {
          final self = Courier.instance.self?.address;
          final seats = Stage.instance.seated(widget.room.id).entries.toList()
            ..sort((alpha, beta) {
              if (alpha.key == self) return -1;
              if (beta.key == self) return 1;
              return alpha.value.seen.compareTo(beta.value.seen);
            });

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(Palette.block),
                  ),
                  child: Row(
                    children: [
                      const TestTubeBoldDuotoneIcon(),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          widget.call
                              ? 'Experimental. Voices travel peer to peer over Tor, encrypted with the group key, so expect about a second of delay.'
                              : 'Experimental. Voices travel peer to peer over Tor, encrypted with the community key, so expect about a second of delay.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: seats.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(40),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 72,
                                height: 72,
                                decoration: BoxDecoration(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.surfaceContainer,
                                  shape: BoxShape.circle,
                                ),
                                child: Center(
                                  child: HeadphonesRoundSoundBoldDuotoneIcon(
                                    size: 30,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurface,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Nobody Is Talking',
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Join, and members who come in will hear you.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : GridView.count(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                        crossAxisCount: 2,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 1.15,
                        children: seats.map((MapEntry<String, Seat> entry) {
                          final address = entry.key;
                          final seat = entry.value;
                          final speaking = !seat.muted && seat.level > 0.12;
                          final name = Mesh.instance.called(
                            widget.community.id,
                            address,
                          );
                          final trustee = Courier.instance.roster[address];
                          final member = Mesh.instance
                              .members(widget.community.id)
                              .where((item) => item.address == address);
                          return Container(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            decoration: BoxDecoration(
                              color: Theme.of(
                                context,
                              ).colorScheme.surfaceContainer,
                              borderRadius: BorderRadius.circular(
                                Palette.block,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 120),
                                  padding: const EdgeInsets.all(3),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: speaking
                                          ? const Color(0xFF34C759)
                                          : Colors.transparent,
                                      width: 3,
                                    ),
                                  ),
                                  child: trustee != null
                                      ? Portrait(
                                          address: address,
                                          size: 64,
                                          presence: false,
                                        )
                                      : Avatar(
                                          label: name,
                                          size: 64,
                                          image: address == self
                                              ? Courier.instance.me.avatar
                                              : member.isEmpty
                                              ? null
                                              : member.first.avatar,
                                        ),
                                ),
                                const SizedBox(height: 10),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      if (seat.muted) ...[
                                        MicrophoneOffBoldDuotoneIcon(
                                          size: 14,
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.error,
                                        ),
                                        const SizedBox(width: 4),
                                      ],
                                      Flexible(
                                        child: Text(
                                          address == self
                                              ? '$name (you)'
                                              : name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(
                                            context,
                                          ).textTheme.labelLarge,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                  child: here
                      ? Row(
                          children: [
                            IconButton.filledTonal(
                              iconSize: 26,
                              tooltip: Stage.instance.muted ? 'Unmute' : 'Mute',
                              style: IconButton.styleFrom(
                                minimumSize: const Size(56, 56),
                                backgroundColor: Stage.instance.muted
                                    ? Theme.of(context).colorScheme.error
                                          .withValues(alpha: 0.12)
                                    : null,
                              ),
                              onPressed: () =>
                                  Stage.instance.mute(!Stage.instance.muted),
                              icon: Sign(
                                Stage.instance.muted
                                    ? const MicrophoneOffBoldDuotoneIcon()
                                    : const MicrophoneBoldDuotoneIcon(),
                                color: Stage.instance.muted
                                    ? Theme.of(context).colorScheme.error
                                    : null,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(56),
                                  backgroundColor: Theme.of(
                                    context,
                                  ).colorScheme.error,
                                  foregroundColor: Theme.of(
                                    context,
                                  ).colorScheme.onError,
                                ),
                                onPressed: Stage.instance.leave,
                                icon: const EndCallRoundedBoldDuotoneIcon(),
                                label: Text(
                                  widget.call ? 'Hang Up' : 'Leave Room',
                                ),
                              ),
                            ),
                          ],
                        )
                      : FilledButton.icon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(56),
                            backgroundColor: const Color(0xFF23834A),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: joining ? null : join,
                          icon: const HeadphonesRoundSoundBoldDuotoneIcon(),
                          label: Text(
                            widget.call
                                ? seats.isEmpty
                                      ? 'Start Call'
                                      : 'Join Call'
                                : seats.isEmpty
                                ? 'Join Voice'
                                : 'Join ${seats.length} ${seats.length == 1 ? 'Person' : 'People'}',
                          ),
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
