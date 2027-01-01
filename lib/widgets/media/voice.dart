import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold/circle.dart';
import 'package:flutter_solar_icons/bold/pause.dart';
import 'package:flutter_solar_icons/bold/play.dart';
import 'package:flutter_solar_icons/bold_duotone/plane_2.dart';
import 'package:flutter_solar_icons/bold_duotone/trash_bin_minimalistic.dart';
import 'package:zephyron/app/theme.dart';
import 'package:record/record.dart';
import 'package:zephyron/models/chat/message.dart';
import 'package:zephyron/services/security/locker.dart';
import 'package:zephyron/services/media/playback.dart';
import 'package:zephyron/widgets/frame/sign.dart';

typedef Recording = ({Uint8List bytes, Duration duration});

class Recorder extends StatefulWidget {
  static const Duration ceiling = Duration(minutes: 10);

  final ValueChanged<Recording> done;
  final VoidCallback cancel;

  final Duration limit;

  const Recorder({
    super.key,
    required this.done,
    required this.cancel,
    this.limit = ceiling,
  });

  @override
  State<Recorder> createState() => _Recorder();
}

class _Recorder extends State<Recorder> {
  final AudioRecorder recorder = AudioRecorder();
  final Stopwatch watch = Stopwatch();
  final List<double> levels = [];
  StreamSubscription<Amplitude>? meter;
  Timer? ticker;
  String? path;
  bool live = false;
  bool finishing = false;

  @override
  void initState() {
    super.initState();
    start();
  }

  Future<void> start() async {
    try {
      if (!await recorder.hasPermission()) {
        widget.cancel();
        return;
      }
      path =
          '${(await Locker.queue()).path}/voice-${DateTime.now().millisecondsSinceEpoch}.m4a';
      await recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 48000,
          sampleRate: 32000,
          numChannels: 1,
          noiseSuppress: true,
          echoCancel: true,
        ),
        path: path!,
      );
      watch.start();
      meter = recorder
          .onAmplitudeChanged(const Duration(milliseconds: 120))
          .listen((amplitude) {
            final level = ((amplitude.current + 50) / 50).clamp(0.05, 1.0);
            setState(() {
              levels.add(level);
              if (levels.length > 48) levels.removeAt(0);
            });
          });
      ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (watch.elapsed >= widget.limit) finish();
        if (mounted) setState(() {});
      });
      if (mounted) setState(() => live = true);
    } catch (_) {
      widget.cancel();
    }
  }

  Future<void> finish() async {
    if (finishing) return;
    finishing = true;
    watch.stop();
    ticker?.cancel();
    await meter?.cancel();
    try {
      final file = File((await recorder.stop()) ?? path!);
      final bytes = await file.readAsBytes();
      await file.delete();
      if (watch.elapsed < const Duration(milliseconds: 600) || bytes.isEmpty) {
        widget.cancel();
        return;
      }
      widget.done((bytes: bytes, duration: watch.elapsed));
    } catch (_) {
      widget.cancel();
    }
  }

  @override
  void dispose() {
    ticker?.cancel();
    meter?.cancel();
    recorder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          tooltip: 'Discard',
          style: Palette.round(Theme.of(context).colorScheme, size: 44),
          icon: TrashBinMinimalisticBoldDuotoneIcon(
            color: Theme.of(context).colorScheme.error,
          ),
          onPressed: () async {
            if (finishing) return;
            finishing = true;
            ticker?.cancel();
            await meter?.cancel();
            try {
              await recorder.cancel();
            } catch (_) {}
            widget.cancel();
          },
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Row(
              children: [
                AnimatedOpacity(
                  opacity: live && watch.elapsed.inMilliseconds % 1000 < 600
                      ? 1
                      : 0.25,
                  duration: const Duration(milliseconds: 200),
                  child: CircleBoldIcon(
                    size: 10,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  length(watch.elapsed),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Wave(
                    levels: levels,
                    progress: 1,
                    color: Theme.of(context).colorScheme.onSurface,
                    faded: Theme.of(
                      context,
                    ).colorScheme.onSurface.withValues(alpha: 0.25),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        IconButton.filled(
          tooltip: 'Send voice message',
          style: Palette.solid(Theme.of(context).colorScheme),
          onPressed: live ? finish : null,
          icon: const Plane2BoldDuotoneIcon(),
        ),
      ],
    );
  }
}

class Wave extends StatelessWidget {
  final List<double> levels;
  final double progress;
  final Color color;
  final Color faded;

  const Wave({
    super.key,
    required this.levels,
    required this.progress,
    required this.color,
    required this.faded,
  });

  static List<double> shape(String seed, int count) {
    final random = Random(seed.hashCode);
    return List.generate(count, (index) {
      final scale = sin(index / count * pi);
      return (0.25 + random.nextDouble() * 0.75) * (0.4 + 0.6 * scale);
    });
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 28,
      child: LayoutBuilder(
        builder: (context, box) {
          final count = max(1, (box.maxWidth / 5).floor());
          final visible = levels.length >= count
              ? levels.sublist(levels.length - count)
              : [...List.filled(count - levels.length, 0.08), ...levels];
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              for (var index = 0; index < visible.length; index++)
                Expanded(
                  child: Center(
                    child: Container(
                      width: 3,
                      height: 4 + 24 * visible[index],
                      decoration: BoxDecoration(
                        color: index / visible.length <= progress
                            ? color
                            : faded,
                        borderRadius: BorderRadius.circular(2),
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

class Memo extends StatefulWidget {
  final Message message;
  final Color foreground;

  const Memo({super.key, required this.message, required this.foreground});

  @override
  State<Memo> createState() => _Memo();
}

class _Memo extends State<Memo> {
  late final List<double> levels = Wave.shape(widget.message.id, 40);
  Playback? player;
  Duration position = Duration.zero;
  Duration? total;
  bool playing = false;
  bool loading = false;

  Future<Playback> open(String path) async {
    final created = await Playback.open(path);
    created.addListener(() {
      if (!mounted) return;
      setState(() {
        position = created.position;
        playing = created.playing;
        if (created.duration > Duration.zero) total = created.duration;
      });
    });
    if (created.duration > Duration.zero) total = created.duration;
    return created;
  }

  @override
  void dispose() {
    player?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tone = widget.foreground;
    final duration = total ?? widget.message.duration;
    final progress = duration.inMilliseconds == 0
        ? 0.0
        : position.inMilliseconds / duration.inMilliseconds;
    return SizedBox(
      width: 230,
      child: Row(
        children: [
          SizedBox(
            width: 40,
            height: 40,
            child: loading
                ? Padding(
                    padding: const EdgeInsets.all(10),
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: tone,
                    ),
                  )
                : IconButton(
                    padding: EdgeInsets.zero,
                    style: IconButton.styleFrom(
                      backgroundColor: tone.withValues(alpha: 0.12),
                    ),
                    tooltip: playing ? 'Pause' : 'Play',
                    onPressed: () async {
                      final current = player;
                      if (current != null && playing) {
                        await current.pause();
                        return;
                      }
                      if (current == null) {
                        setState(() => loading = true);
                        try {
                          player = await open(
                            (await Locker.export(widget.message)).path,
                          );
                        } catch (_) {
                          if (mounted) {
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Could not play this voice message.',
                                ),
                              ),
                            );
                          }
                          return;
                        } finally {
                          if (mounted) setState(() => loading = false);
                        }
                      }
                      await player!.play();
                    },
                    icon: Sign(
                      playing ? const PauseBoldIcon() : const PlayBoldIcon(),
                      color: tone,
                      size: 26,
                    ),
                  ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Wave(
                  levels: levels,
                  progress: progress,
                  color: tone,
                  faded: tone.withValues(alpha: 0.3),
                ),
                const SizedBox(height: 2),
                Text(
                  playing || position > Duration.zero
                      ? length(position)
                      : length(duration),
                  style: TextStyle(
                    color: tone.withValues(alpha: 0.75),
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
