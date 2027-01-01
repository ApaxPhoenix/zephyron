import 'package:flutter/material.dart';
import 'package:zephyron/services/transport/lora.dart';
import 'package:zephyron/widgets/chat/stamp.dart';
import 'package:zephyron/widgets/frame/section.dart';

class Specs extends StatelessWidget {
  final String? station;

  const Specs({super.key, this.station});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Lora.instance,
      builder: (context, _) {
        final lora = Lora.instance;
        final peer = lora.stations[station];
        return Scaffold(
          appBar: AppBar(
            title: Text(
              station == null ? 'This Device' : 'Node ${station!.substring(4)}',
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              Group(
                children: [
                  for (final (label, value) in [
                    if (station == null) ...[
                      ('Node', lora.online ? lora.id : null),
                      ('Firmware', lora.specs['VER']),
                      ('Address', lora.specs['ADDRESS']),
                      ('Network', lora.specs['NETWORKID']),
                      ('Frequency (Hz)', lora.specs['BAND']),
                      ('Radio settings', lora.specs['PARAMETER']),
                      ('Power (dBm)', lora.specs['CRFOP']),
                    ] else ...[
                      ('Node', station),
                      ('Last heard', peer == null ? null : ago(peer.seen)),
                      ('Relays between', peer == null ? null : '${peer.hops}'),
                      (
                        'Signal, last link',
                        peer == null ? null : '${peer.rssi} dBm',
                      ),
                      ('Noise margin', peer == null ? null : '${peer.snr} dB'),
                    ],
                  ])
                    ListTile(
                      title: Text(label),
                      trailing: Text(
                        value ?? '—',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
