import 'dart:isolate';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/camera.dart';
import 'package:flutter_solar_icons/bold_duotone/clapperboard_play.dart';
import 'package:flutter_solar_icons/bold_duotone/gallery.dart';
import 'package:flutter_solar_icons/bold_duotone/global.dart';
import 'package:flutter_solar_icons/bold_duotone/trash_bin_minimalistic.dart';
import 'package:zephyron/widgets/media/gifs.dart';
import 'package:zephyron/models/community/community.dart';
import 'package:zephyron/services/transport/mesh.dart';
import 'package:zephyron/services/media/explorer.dart';
import 'package:zephyron/services/transport/web.dart';
import 'package:zephyron/widgets/person/avatar.dart';
import 'package:zephyron/widgets/media/crop.dart';
import 'package:zephyron/widgets/frame/sheet.dart';

class Creation extends StatefulWidget {
  final String? id;

  const Creation({super.key, this.id});

  @override
  State<Creation> createState() => _Creation();
}

class _Creation extends State<Creation> {
  final GlobalKey<FormState> key = GlobalKey<FormState>();
  late final Community? existing = widget.id == null
      ? null
      : Mesh.instance.communities[widget.id];
  late final TextEditingController name = TextEditingController(
    text: existing?.name ?? '',
  );
  late final TextEditingController about = TextEditingController(
    text: existing?.about ?? '',
  );
  late Uint8List? icon = existing?.icon;
  late Uint8List? banner = existing?.banner;
  bool busy = false;

  @override
  void dispose() {
    name.dispose();
    about.dispose();
    super.dispose();
  }

  void warn(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<Uint8List?> pick() async {
    try {
      final chosen = await Explorer.picture(limit: 2048, quality: 92);
      return chosen == null ? null : await chosen.bytes();
    } catch (_) {
      warn('Could not open that picture.');
      return null;
    }
  }

  Future<Uint8List?> fit(Uint8List bytes, int limit) async {
    if (bytes.length <= limit) return bytes;
    setState(() => busy = true);
    try {
      final small = await Isolate.run(() => Cropper.shrink(bytes, limit));
      if (small == null) warn('That GIF is too large even when shrunk.');
      return small;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    if (!key.currentState!.validate()) return;
    setState(() => busy = true);
    final navigator = Navigator.of(context);
    try {
      final current = existing;
      if (current == null) {
        navigator.pushReplacementNamed(
          '/dashboard/communities/community',
          arguments: {
            'community': (await Mesh.instance.create(
              name: name.text,
              about: about.text,
              icon: icon,
              banner: banner,
            )).id,
          },
        );
      } else {
        await Mesh.instance.label(
          current,
          name: name.text.trim(),
          about: about.text.trim(),
          icon: icon,
          plain: icon == null && current.icon != null,
          banner: identical(banner, current.banner) ? null : banner,
          slim: banner == null && current.banner != null,
        );
        navigator.pop();
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = existing != null;

    return Scaffold(
      appBar: AppBar(
        leading: const CloseButton(),
        title: Text(editing ? 'Edit Community' : 'New Community'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
          child: Form(
            key: key,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 190,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Material(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(16),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: busy
                              ? null
                              : () async {
                                  await Sheets.actions(
                                    context,
                                    items: [
                                      Command(
                                        icon: const GalleryBoldDuotoneIcon(),
                                        label: 'Choose a Photo',
                                        run: () async {
                                          final bytes = await pick();
                                          if (bytes == null || !mounted) return;
                                          if (Cropper.animated(bytes)) {
                                            final fitted = await fit(
                                              bytes,
                                              Mesh.banners,
                                            );
                                            if (fitted != null) {
                                              setState(() => banner = fitted);
                                            }
                                            return;
                                          }
                                          final cropped = await Cropper.open(
                                            this.context,
                                            bytes,
                                            aspect: 3,
                                            round: false,
                                            width: 900,
                                            title: 'Crop Banner',
                                          );
                                          if (cropped == null) return;
                                          final fitted = await fit(
                                            cropped,
                                            Mesh.banners,
                                          );
                                          if (fitted != null) {
                                            setState(() => banner = fitted);
                                          }
                                        },
                                      ),
                                      if (Giphy.ready)
                                        Command(
                                          icon:
                                              const ClapperboardPlayBoldDuotoneIcon(),
                                          label: 'Search GIPHY',
                                          run: () async {
                                            final chosen = await Gifs.show(
                                              context,
                                            );
                                            if (chosen == null) return;
                                            final fitted = await fit(
                                              chosen.bytes,
                                              Mesh.banners,
                                            );
                                            if (fitted != null) {
                                              setState(() => banner = fitted);
                                            }
                                          },
                                        ),
                                      if (banner != null)
                                        Command(
                                          icon:
                                              const TrashBinMinimalisticBoldDuotoneIcon(),
                                          label: 'Remove Banner',
                                          destructive: true,
                                          run: () =>
                                              setState(() => banner = null),
                                        ),
                                    ],
                                  );
                                },
                          child: Cover(
                            banner: banner,
                            height: 136,
                            radius: BorderRadius.circular(16),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 12,
                        right: 12,
                        child: IgnorePointer(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              banner == null ? 'Add Banner' : 'Edit Banner',
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(color: Colors.white),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 16,
                        top: 92,
                        child: GestureDetector(
                          onTap: busy
                              ? null
                              : () async {
                                  final bytes = await pick();
                                  if (bytes == null || !mounted) return;
                                  if (Cropper.animated(bytes)) {
                                    final fitted = await fit(bytes, Mesh.icons);
                                    if (fitted != null) {
                                      setState(() => icon = fitted);
                                    }
                                    return;
                                  }
                                  final cropped = await Cropper.open(
                                    this.context,
                                    bytes,
                                    round: false,
                                    width: 320,
                                    title: 'Crop Icon',
                                  );
                                  if (cropped == null) return;
                                  if (cropped.length > Mesh.icons) {
                                    warn('That picture is too large.');
                                    return;
                                  }
                                  setState(() => icon = cropped);
                                },
                          child: Container(
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.surface,
                              borderRadius: BorderRadius.circular(28),
                            ),
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Crest(
                                  label: name.text.isEmpty ? '?' : name.text,
                                  image: icon,
                                  size: 84,
                                ),
                                Positioned(
                                  right: -4,
                                  bottom: -4,
                                  child: Container(
                                    padding: const EdgeInsets.all(7),
                                    decoration: BoxDecoration(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.surface,
                                        width: 3,
                                      ),
                                    ),
                                    child: CameraBoldDuotoneIcon(
                                      size: 15,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text('Name', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 10),
                TextFormField(
                  controller: name,
                  maxLength: Community.names,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    hintText: 'What should people call it?',
                  ),
                  onChanged: (_) => setState(() {}),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Give your community a name'
                      : null,
                ),
                const SizedBox(height: 12),
                Text(
                  'Description',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: about,
                  maxLength: Community.descriptions,
                  minLines: 2,
                  maxLines: 4,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText: 'What is it for?',
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const GlobalBoldDuotoneIcon(),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          editing
                              ? 'Any member can change these. The newest change shows for everyone.'
                              : 'Nobody owns a community, including you. Every member can invite people, add channels and change this description; you will simply be listed first.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                ElevatedButton(
                  onPressed: busy ? null : save,
                  child: busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(editing ? 'Save Changes' : 'Create Community'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
