import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/camera.dart';
import 'package:flutter_solar_icons/bold_duotone/clapperboard_play.dart';
import 'package:flutter_solar_icons/bold_duotone/file_text.dart';
import 'package:flutter_solar_icons/bold_duotone/gallery.dart';
import 'package:flutter_solar_icons/bold_duotone/plane_2.dart';
import 'package:flutter_solar_icons/bold_duotone/user_rounded.dart';
import 'package:flutter_solar_icons/bold_duotone/videocamera.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/widgets/media/gifs.dart';
import 'package:zephyron/models/chat/enums.dart';
import 'package:zephyron/models/chat/message.dart';
import 'package:zephyron/models/person/trustee.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/security/locker.dart';
import 'package:zephyron/services/media/explorer.dart';
import 'package:zephyron/services/media/still.dart';
import 'package:zephyron/widgets/person/avatar.dart';
import 'package:zephyron/widgets/form/consent.dart';
import 'package:zephyron/widgets/frame/sheet.dart';
import 'package:zephyron/widgets/frame/sign.dart';
import 'package:zephyron/widgets/media/video.dart';

Future<({int width, int height})> dimensions(Uint8List bytes) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final result = (width: descriptor.width, height: descriptor.height);
    descriptor.dispose();
    buffer.dispose();
    return result;
  } catch (_) {
    return (width: 0, height: 0);
  }
}

class Attach {
  static Future<void> menu(BuildContext context, String peer) {
    void warn(String text) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(behavior: SnackBarBehavior.floating, content: Text(text)),
      );
    }

    Future<void> picture({bool camera = false}) async {
      try {
        if (camera && !await Consent.camera.fetch(context)) return;
        final chosen = await Explorer.picture(camera: camera);
        if (chosen == null) return;
        final bytes = await chosen.bytes();
        final size = await dimensions(bytes);
        final animated = chosen.name.toLowerCase().endsWith('.gif');
        if (!context.mounted) return;
        final caption = await Preview.show(
          context,
          bytes: bytes,
          name: chosen.name,
          media: true,
        );
        if (caption == null) return;
        await Courier.instance.attach(
          peer,
          bytes,
          kind: animated ? Kind.gif : Kind.image,
          name: chosen.name,
          width: size.width,
          height: size.height,
          caption: caption,
        );
      } on FormatException catch (error) {
        warn(error.message);
      } catch (_) {
        warn('Could not attach that photo.');
      }
    }

    Widget option(Widget icon, String label, VoidCallback run) {
      return Builder(
        builder: (sheet) => InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            Navigator.pop(sheet);
            run();
          },
          child: Container(
            width: 104,
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Sign(
                    icon,
                    color: Theme.of(context).colorScheme.onSurface,
                    size: 25,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Sheets.handle(sheet),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 4,
                runSpacing: 4,
                children: [
                  option(
                    const GalleryBoldDuotoneIcon(),
                    'Gallery',
                    () => picture(),
                  ),
                  option(
                    const CameraBoldDuotoneIcon(),
                    'Camera',
                    () => picture(camera: true),
                  ),
                  option(const VideocameraBoldDuotoneIcon(), 'Video', () async {
                    try {
                      final chosen = await Explorer.video();
                      if (chosen == null) return;
                      if (chosen.size > Locker.limit) {
                        await chosen.drop();
                        warn(
                          'Videos are limited to 25 MB. Try a shorter clip.',
                        );
                        return;
                      }
                      final detail = await probe(chosen.file);
                      final thumb = await Still.pick(chosen.path);
                      final bytes = await chosen.bytes();
                      if (!context.mounted) return;
                      final caption = await Preview.show(
                        context,
                        bytes: bytes,
                        name: chosen.name,
                        media: false,
                      );
                      if (caption == null) return;
                      final mime = Locker.mime(chosen.name);
                      await Courier.instance.attach(
                        peer,
                        bytes,
                        kind: Kind.video,
                        name: chosen.name,
                        mime: mime.startsWith('video/') ? mime : 'video/mp4',
                        width: detail.width,
                        height: detail.height,
                        duration: detail.duration.inMilliseconds,
                        thumb: thumb,
                        caption: caption,
                      );
                    } on FormatException catch (error) {
                      warn(error.message);
                    } catch (_) {
                      warn('Could not attach that video.');
                    }
                  }),
                  option(
                    const ClapperboardPlayBoldDuotoneIcon(),
                    'GIF',
                    () async {
                      final chosen = await Gifs.show(context);
                      if (chosen == null) return;
                      try {
                        await Courier.instance.attach(
                          peer,
                          chosen.bytes,
                          kind: Kind.gif,
                          name: 'giphy-${chosen.gif.id}.gif',
                          mime: 'image/gif',
                          width: chosen.gif.width,
                          height: chosen.gif.height,
                        );
                      } catch (_) {
                        warn('Could not attach that GIF.');
                      }
                    },
                  ),
                  option(const FileTextBoldDuotoneIcon(), 'File', () async {
                    try {
                      final chosen = await Explorer.file();
                      if (chosen == null) return;
                      if (chosen.size > Locker.limit) {
                        await chosen.drop();
                        warn('Files are limited to 25 MB.');
                        return;
                      }
                      final bytes = await chosen.bytes();
                      final name = chosen.name;
                      final mime = Locker.mime(name);
                      final image = mime.startsWith('image/');
                      final size = image
                          ? await dimensions(bytes)
                          : (width: 0, height: 0);
                      if (!context.mounted) return;
                      final caption = await Preview.show(
                        context,
                        bytes: bytes,
                        name: name,
                        media: image,
                      );
                      if (caption == null) return;
                      await Courier.instance.attach(
                        peer,
                        bytes,
                        kind: mime == 'image/gif'
                            ? Kind.gif
                            : image
                            ? Kind.image
                            : Kind.file,
                        name: name,
                        mime: mime,
                        width: size.width,
                        height: size.height,
                        caption: caption,
                      );
                    } on FormatException catch (error) {
                      warn(error.message);
                    } catch (_) {
                      warn('Could not attach that file.');
                    }
                  }),
                  option(
                    const UserRoundedBoldDuotoneIcon(),
                    'Trustee',
                    () async {
                      final chosen = await Chooser.show(
                        context,
                        title: 'Share a trustee',
                        exclude: {peer},
                      );
                      if (chosen == null) return;
                      await Courier.instance.share(peer, chosen);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Sent peer to peer over Tor and stored encrypted on both devices',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class Preview extends StatefulWidget {
  final Uint8List bytes;
  final String name;
  final bool media;

  const Preview({
    super.key,
    required this.bytes,
    required this.name,
    required this.media,
  });

  static Future<String?> show(
    BuildContext context, {
    required Uint8List bytes,
    required String name,
    required bool media,
  }) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => Preview(bytes: bytes, name: name, media: media),
    );
  }

  @override
  State<Preview> createState() => _Preview();
}

class _Preview extends State<Preview> {
  final TextEditingController caption = TextEditingController();

  @override
  void dispose() {
    caption.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height;

    return AnimatedPadding(
      duration: const Duration(milliseconds: 150),
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Sheets.handle(context),
            if (widget.media)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: height * 0.45),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Image.memory(widget.bytes, fit: BoxFit.contain),
                ),
              )
            else
              ListTile(
                leading: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Center(child: FileTextBoldDuotoneIcon()),
                ),
                title: Text(
                  widget.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(measure(widget.bytes.length)),
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: caption,
                    minLines: 1,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: Palette.field(context, 'Add a caption'),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'Send',
                  style: Palette.solid(Theme.of(context).colorScheme),
                  icon: const Plane2BoldDuotoneIcon(),
                  onPressed: () => Navigator.pop(context, caption.text),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class Chooser extends StatelessWidget {
  final String title;
  final Set<String> exclude;

  const Chooser({super.key, required this.title, this.exclude = const {}});

  static Future<Trustee?> show(
    BuildContext context, {
    required String title,
    Set<String> exclude = const {},
  }) {
    return showModalBottomSheet<Trustee>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => Chooser(title: title, exclude: exclude),
    );
  }

  @override
  Widget build(BuildContext context) {
    final peers =
        Courier.instance.roster.values
            .where((item) => item.trusted && !exclude.contains(item.address))
            .toList()
          ..sort((alpha, beta) => alpha.label.compareTo(beta.label));

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.7,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 12),
          Sheets.handle(context),
          Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          if (peers.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                'No other trustees yet.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 16),
                itemCount: peers.length,
                itemBuilder: (context, index) {
                  final peer = peers[index];
                  return ListTile(
                    leading: Portrait(address: peer.address, size: 42),
                    title: Text(
                      peer.label,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      peer.address,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: Palette.mono,
                        fontSize: 12,
                      ),
                    ),
                    onTap: () => Navigator.pop(context, peer),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
