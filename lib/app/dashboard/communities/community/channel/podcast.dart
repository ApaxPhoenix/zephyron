import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold/pause.dart';
import 'package:flutter_solar_icons/bold/play.dart';
import 'package:flutter_solar_icons/bold_duotone/download_minimalistic.dart';
import 'package:flutter_solar_icons/bold_duotone/file_audio.dart';
import 'package:flutter_solar_icons/bold_duotone/microphone.dart';
import 'package:flutter_solar_icons/bold_duotone/podcast.dart';
import 'package:flutter_solar_icons/linear/add.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/app/dashboard/communities/page.dart';
import 'package:zephyron/models/community/enums.dart';
import 'package:zephyron/models/community/community.dart';
import 'package:zephyron/models/chat/message.dart';
import 'package:zephyron/services/transport/broadcast.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/security/locker.dart';
import 'package:zephyron/services/transport/mesh.dart';
import 'package:zephyron/services/media/explorer.dart';
import 'package:zephyron/services/media/playback.dart';
import 'package:zephyron/services/media/still.dart';
import 'package:zephyron/widgets/person/avatar.dart';
import 'package:zephyron/widgets/form/consent.dart';
import 'package:zephyron/widgets/frame/sheet.dart';
import 'package:zephyron/widgets/frame/sign.dart';
import 'package:zephyron/widgets/chat/stamp.dart';
import 'package:zephyron/widgets/media/voice.dart';
import 'package:zephyron/widgets/frame/plate.dart';

class Podcast extends StatefulWidget {
  final Community community;
  final Room room;

  const Podcast({super.key, required this.community, required this.room});

  @override
  State<Podcast> createState() => _Podcast();
}

class _Podcast extends State<Podcast> {
  bool busy = false;

  void warn(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<Recording?> record() async {
    if (!await Consent.microphone.fetch(context) || !mounted) return null;
    return showModalBottomSheet<Recording>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      useSafeArea: true,
      builder: (sheet) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: Sheets.handle(sheet)),
                Text(
                  'Recording an Episode',
                  style: Theme.of(sheet).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Up to an hour. Send it when you are done, or discard it to start again.',
                  style: Theme.of(sheet).textTheme.bodySmall,
                ),
                const SizedBox(height: 20),
                Recorder(
                  limit: const Duration(hours: 1),
                  done: (take) => Navigator.pop(sheet, take),
                  cancel: () => Navigator.pop(sheet),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<({Uint8List bytes, Duration duration, String mime})?> file() async {
    try {
      final chosen = await Explorer.file(type: 'audio/*');
      if (chosen == null) return null;
      if (chosen.size > Broadcast.limit) {
        await chosen.drop();
        warn('Episodes are limited to 50 MB.');
        return null;
      }
      final duration = (await Still.check(chosen.path)).duration;
      final mime = Locker.mime(chosen.name);
      return (
        bytes: await chosen.bytes(),
        duration: duration,
        mime: mime.startsWith('audio/') ? mime : 'audio/mp4',
      );
    } catch (_) {
      warn('Could not open that audio file.');
      return null;
    }
  }

  Future<({String title, String about})?> detail() async {
    final title = TextEditingController();
    final about = TextEditingController();
    final result = await showDialog<({String title, String about})>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Episode Details'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: title,
              autofocus: true,
              maxLength: 120,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(hintText: 'Title'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: about,
              minLines: 2,
              maxLines: 4,
              maxLength: 1000,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'What is it about? (optional)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => title.text.trim().isEmpty
                ? null
                : Navigator.pop(dialog, (
                    title: title.text.trim(),
                    about: about.text.trim(),
                  )),
            child: const Text('Publish'),
          ),
        ],
      ),
    );
    title.dispose();
    about.dispose();
    return result;
  }

  Future<void> create() async {
    final source = await Sheets.pick<String>(
      context,
      title: 'New Episode',
      subtitle:
          'Members download it from you, then from each other, encrypted with the community key.',
      current: '',
      options: [
        Choice(
          value: 'record',
          label: 'Record Now',
          hint: 'Up to an hour from your microphone',
          leading: const MicrophoneBoldDuotoneIcon(),
        ),
        Choice(
          value: 'file',
          label: 'Choose an Audio File',
          hint: 'Up to 50 MB',
          leading: const FileAudioBoldDuotoneIcon(),
        ),
      ],
    );
    if (source == null || !mounted) return;

    Uint8List? bytes;
    var duration = Duration.zero;
    var mime = 'audio/mp4';
    if (source == 'record') {
      final take = await record();
      if (take == null) return;
      bytes = take.bytes;
      duration = take.duration;
    } else {
      final chosen = await file();
      if (chosen == null) return;
      bytes = chosen.bytes;
      duration = chosen.duration;
      mime = chosen.mime;
    }
    if (!mounted) return;
    final data = await detail();
    if (data == null) return;

    setState(() => busy = true);
    try {
      await Broadcast.instance.publish(
        widget.community,
        widget.room.id,
        bytes: bytes,
        title: data.title,
        about: data.about,
        duration: duration,
        mime: mime,
      );
      warn('Episode published.');
    } on FormatException catch (error) {
      warn(error.message);
    } catch (_) {
      warn('Could not publish that episode.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 8,
        centerTitle: false,
        title: Plate(
          face: SizedBox.square(
            dimension: 34,
            child: Center(
              child: Mark(
                kind: Space.podcast,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          name: widget.room.name,
          caption: widget.community.name,
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        elevation: 0,
        highlightElevation: 0,
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Theme.of(context).colorScheme.onPrimary,
        shape: const StadiumBorder(),
        onPressed: busy ? null : create,
        icon: busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const AddLinearIcon(),
        label: const Text('New Episode'),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([Mesh.instance, Broadcast.instance]),
        builder: (context, _) {
          final episodes = Broadcast.instance.episodes(
            widget.community.id,
            widget.room.id,
          );
          if (episodes.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(40),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceContainer,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: PodcastBoldDuotoneIcon(
                          size: 30,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'No Episodes Yet',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Record one or upload an audio file. Every member who listens helps pass it on.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 104),
            itemCount: episodes.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) => Episode(
              key: ValueKey(episodes[index].id),
              community: widget.community,
              post: episodes[index],
            ),
          );
        },
      ),
    );
  }
}

class Episode extends StatefulWidget {
  final Community community;
  final Post post;

  const Episode({super.key, required this.community, required this.post});

  @override
  State<Episode> createState() => _Episode();
}

class _Episode extends State<Episode> {
  Playback? player;
  bool? kept;
  bool playing = false;
  bool opening = false;
  Duration position = Duration.zero;
  Duration? total;

  String get blob => Broadcast.blob(widget.post);

  @override
  void initState() {
    super.initState();
    check();
    Broadcast.instance.addListener(check);
  }

  @override
  void dispose() {
    Broadcast.instance.removeListener(check);
    player?.close();
    super.dispose();
  }

  Future<void> check() async {
    final here = await Broadcast.instance.held(blob);
    if (mounted && here != kept) setState(() => kept = here);
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final name = Mesh.instance.called(widget.community.id, post.author);
    final duration =
        total ?? Duration(milliseconds: post.meta['duration'] as int? ?? 0);
    final size = post.meta['size'] as int? ?? 0;
    final about = post.meta['about'] as String? ?? '';
    final loading = Broadcast.instance.progress[blob];
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Courier.instance.roster[post.author] != null
                    ? Portrait(address: post.author, size: 32, presence: false)
                    : Avatar(label: name, size: 32),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '$name · ${brief(post.time)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Text(
                  '${length(duration)} · ${measure(size)}',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              post.text,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            if (about.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                about,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ],
            const SizedBox(height: 14),
            if (kept == true)
              Row(
                children: [
                  IconButton.filled(
                    tooltip: playing ? 'Pause' : 'Play',
                    style: Palette.solid(Theme.of(context).colorScheme),
                    onPressed: opening
                        ? null
                        : () async {
                            final current = player;
                            if (current != null) {
                              playing
                                  ? await current.pause()
                                  : await current.play();
                              return;
                            }
                            setState(() => opening = true);
                            try {
                              final created = await Playback.open(
                                (await Locker.stage(
                                  blob,
                                  'episode.m4a',
                                  await Broadcast.instance.audio(blob),
                                )).path,
                              );
                              created.addListener(() {
                                if (!mounted) return;
                                setState(() {
                                  position = created.position;
                                  playing = created.playing;
                                  if (created.duration > Duration.zero) {
                                    total = created.duration;
                                  }
                                });
                              });
                              player = created;
                              if (position > Duration.zero) {
                                await created.seek(position);
                              }
                              await created.play();
                            } catch (_) {
                              if (mounted) {
                                ScaffoldMessenger.of(this.context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Could not play this episode.',
                                    ),
                                  ),
                                );
                              }
                            } finally {
                              if (mounted) setState(() => opening = false);
                            }
                          },
                    icon: opening
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Sign(
                            playing
                                ? const PauseBoldIcon()
                                : const PlayBoldIcon(),
                          ),
                  ),
                  Expanded(
                    child: Slider(
                      value: duration.inMilliseconds == 0
                          ? 0
                          : (position.inMilliseconds / duration.inMilliseconds)
                                .clamp(0.0, 1.0),
                      onChanged: (value) {
                        final target = Duration(
                          milliseconds: (value * duration.inMilliseconds)
                              .round(),
                        );
                        setState(() => position = target);
                        player?.seek(target);
                      },
                    ),
                  ),
                  Text(
                    length(position),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              )
            else if (loading != null)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: loading > 0 ? loading : null,
                      minHeight: 6,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Fetching from members · ${(loading * 100).round()}%',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ],
              )
            else
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  backgroundColor: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest,
                ),
                onPressed: kept == null
                    ? null
                    : () => Broadcast.instance.fetch(widget.community, post),
                icon: const DownloadMinimalisticBoldDuotoneIcon(size: 18),
                label: const Text('Download'),
              ),
          ],
        ),
      ),
    );
  }
}
