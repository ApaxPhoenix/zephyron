import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/end_call_rounded.dart';
import 'package:flutter_solar_icons/bold_duotone/lock_keyhole_minimalistic.dart';
import 'package:flutter_solar_icons/bold_duotone/microphone.dart';
import 'package:flutter_solar_icons/bold_duotone/microphone_off.dart';
import 'package:flutter_solar_icons/bold_duotone/phone_calling_rounded.dart';
import 'package:zephyron/app/dashboard/communities/community/channel/voice.dart';
import 'package:zephyron/models/chat/message.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/transport/mesh.dart';
import 'package:zephyron/services/media/stage.dart';
import 'package:zephyron/widgets/person/avatar.dart';
import 'package:zephyron/widgets/form/consent.dart';
import 'package:zephyron/widgets/frame/sign.dart';

class Call extends StatefulWidget {
  final String? peer;

  const Call({super.key, this.peer});

  @override
  State<Call> createState() => _Call();
}

class _Call extends State<Call> {
  Timer? ticker;
  Timer? closing;
  bool placing = false;
  bool answering = false;

  Ring? received;

  @override
  void initState() {
    super.initState();
    ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    final peer = widget.peer;
    if (peer == null) return;
    placing = true;
    Stage.instance.closed = null;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final navigator = Navigator.of(context);
      if (!await Consent.microphone.fetch(context)) {
        if (mounted) navigator.pop();
        return;
      }
      if (!mounted) return;
      final position = Stage.instance.connect(peer);
      if (mounted) setState(() => placing = false);
      if (!await position && Stage.instance.closed == null) {
        Stage.instance.closed = 'unreachable';
      }
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    ticker?.cancel();
    closing?.cancel();
    if (Stage.instance.direct) unawaited(Stage.instance.leave());
    super.dispose();
  }

  Future<void> decline() async {
    final navigator = Navigator.of(context);
    await Stage.instance.decline();
    if (mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([Stage.instance, Courier.instance]),
      builder: (context, _) {
        final ring = Stage.instance.direct ? null : Stage.instance.ringing;
        if (ring != null) received = ring;
        final live = Stage.instance.direct;
        if (live) received = null;
        final overflow = !live && ring == null && !placing;
        if (overflow) {
          closing ??= Timer(const Duration(seconds: 2), () {
            if (mounted) Navigator.of(context).maybePop();
          });
        } else {
          closing?.cancel();
          closing = null;
        }

        final group = ring == null || ring.direct
            ? null
            : Mesh.instance.communities[ring.community];
        final peer =
            Stage.instance.peer ?? ring?.from ?? widget.peer ?? received?.from;
        final name = group != null
            ? group.name
            : peer == null
            ? 'Call'
            : Courier.instance.roster[peer]?.label ?? peer.substring(0, 10);
        final connected = Stage.instance.connected;
        final status = live
            ? connected == null
                  ? Stage.instance.outgoing
                        ? 'Calling…'
                        : 'Connecting…'
                  : length(DateTime.now().difference(connected))
            : ring != null
            ? group != null
                  ? '${Mesh.instance.called(group.id, ring.from)} started a call'
                  : 'Incoming voice call'
            : placing
            ? 'Calling…'
            : (switch (Stage.instance.closed) {
                _ when received != null => 'Missed call',
                'busy' => 'Busy',
                'declined' => 'Declined',
                'unanswered' => 'No answer',
                'unreachable' => 'Could not reach them',
                'dropped' => 'Call dropped',
                _ => 'Call ended',
              });

        Widget round({
          required Widget icon,
          required String label,
          required Color background,
          required Color foreground,
          required VoidCallback? press,
        }) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton.filled(
                iconSize: 30,
                tooltip: label,
                style: IconButton.styleFrom(
                  minimumSize: const Size(72, 72),
                  backgroundColor: background,
                  foregroundColor: foreground,
                ),
                onPressed: press,
                icon: Sign(icon),
              ),
              const SizedBox(height: 8),
              Text(label, style: Theme.of(context).textTheme.labelMedium),
            ],
          );
        }

        final ended = round(
          icon: const EndCallRoundedBoldDuotoneIcon(),
          label: 'Hang Up',
          background: Theme.of(context).colorScheme.error,
          foreground: Theme.of(context).colorScheme.onError,
          press: () => Stage.instance.leave(),
        );

        return Scaffold(
          backgroundColor: Theme.of(context).colorScheme.surface,
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 48, 24, 32),
              child: Column(
                children: [
                  const Spacer(),
                  if (group != null)
                    Crest(label: group.name, image: group.icon, size: 120)
                  else if (peer != null)
                    Portrait(address: peer, size: 120, presence: false),
                  const SizedBox(height: 24),
                  Text(
                    name,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    status,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: overflow
                          ? Theme.of(context).colorScheme.error
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      LockKeyholeMinimalisticBoldDuotoneIcon(
                        size: 14,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'End-to-end encrypted, peer to peer over Tor',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(flex: 2),
                  if (live)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        round(
                          icon: Stage.instance.muted
                              ? const MicrophoneOffBoldDuotoneIcon()
                              : const MicrophoneBoldDuotoneIcon(),
                          label: Stage.instance.muted ? 'Unmute' : 'Mute',
                          background: Stage.instance.muted
                              ? Theme.of(
                                  context,
                                ).colorScheme.error.withValues(alpha: 0.14)
                              : Theme.of(
                                  context,
                                ).colorScheme.surfaceContainerHighest,
                          foreground: Stage.instance.muted
                              ? Theme.of(context).colorScheme.error
                              : Theme.of(context).colorScheme.onSurface,
                          press: () =>
                              Stage.instance.mute(!Stage.instance.muted),
                        ),
                        ended,
                      ],
                    )
                  else if (ring != null)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        round(
                          icon: const EndCallRoundedBoldDuotoneIcon(),
                          label: 'Decline',
                          background: Theme.of(context).colorScheme.error,
                          foreground: Theme.of(context).colorScheme.onError,
                          press: answering ? null : decline,
                        ),
                        round(
                          icon: const PhoneCallingRoundedBoldDuotoneIcon(),
                          label: 'Accept',
                          background: const Color(0xFF23834A),
                          foreground: Colors.white,
                          press: answering
                              ? null
                              : () async {
                                  final call = Stage.instance.ringing;
                                  if (call == null) return;
                                  final navigator = Navigator.of(context);
                                  if (!(await Consent.microphone.fetch(
                                        context,
                                      )) ||
                                      !mounted) {
                                    return;
                                  }
                                  setState(() => answering = true);
                                  final answered = await Stage.instance
                                      .accept();
                                  if (!mounted) return;
                                  if (call.direct) {
                                    setState(() => answering = false);
                                    return;
                                  }
                                  final group =
                                      Mesh.instance.communities[call.community];
                                  if (!answered || group == null) {
                                    navigator.pop();
                                    return;
                                  }
                                  navigator.pushReplacement(
                                    MaterialPageRoute<void>(
                                      builder: (_) => Voice(
                                        community: group,
                                        room: Voice.lobby(group),
                                        call: true,
                                      ),
                                    ),
                                  );
                                },
                        ),
                      ],
                    )
                  else if (placing)
                    ended
                  else
                    TextButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: const Text('Close'),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
