import 'dart:isolate';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/camera.dart';
import 'package:flutter_solar_icons/bold_duotone/clapperboard_play.dart';
import 'package:flutter_solar_icons/bold_duotone/folder_open.dart';
import 'package:flutter_solar_icons/bold_duotone/gallery.dart';
import 'package:flutter_solar_icons/bold_duotone/pen_2.dart';
import 'package:flutter_solar_icons/bold_duotone/trash_bin_minimalistic.dart';
import 'package:zephyron/widgets/media/gifs.dart';
import 'package:zephyron/models/person/enums.dart';
import 'package:zephyron/models/person/profile.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/media/explorer.dart';
import 'package:zephyron/services/transport/web.dart';
import 'package:zephyron/widgets/person/avatar.dart';
import 'package:zephyron/widgets/form/consent.dart';
import 'package:zephyron/widgets/media/crop.dart';
import 'package:zephyron/widgets/frame/sheet.dart';

class Persona extends StatefulWidget {
  const Persona({super.key});

  @override
  State<Persona> createState() => _Persona();
}

class _Persona extends State<Persona> {
  final GlobalKey<FormState> key = GlobalKey<FormState>();
  final Profile draft = Courier.instance.me.copy();
  late final TextEditingController name = TextEditingController(
    text: draft.name,
  );
  late final TextEditingController mood = TextEditingController(
    text: draft.mood,
  );
  late final TextEditingController biography = TextEditingController(
    text: draft.biography,
  );
  bool busy = false;

  @override
  void dispose() {
    name.dispose();
    mood.dispose();
    biography.dispose();
    super.dispose();
  }

  void warn(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<Uint8List?> shrink(Uint8List bytes, int limit) async {
    if (bytes.length <= limit) return bytes;
    setState(() => busy = true);
    try {
      final small = await Isolate.run(() => Cropper.shrink(bytes, limit));
      if (small == null) warn('That GIF is too large even when shrunk.');
      return small;
    } catch (_) {
      warn('Could not read that GIF.');
      return null;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> picture() async {
    await Sheets.actions(
      context,
      items: [
        Command(
          icon: const GalleryBoldDuotoneIcon(),
          label: 'Choose from Gallery',
          run: () async {
            final Uint8List? bytes;
            try {
              final chosen = await Explorer.picture(
                camera: false,
                front: true,
                limit: 2048,
                quality: 92,
              );
              bytes = chosen == null ? null : await chosen.bytes();
            } catch (_) {
              warn('Could not open that picture.');
              return;
            }
            if (bytes == null || !mounted) return;
            if (Cropper.animated(bytes)) {
              final fitted = await shrink(bytes, Courier.portrait);
              if (fitted != null) setState(() => draft.avatar = fitted);
              return;
            }
            final cropped = await Cropper.open(context, bytes);
            if (cropped == null) return;
            if (cropped.length > Courier.portrait) {
              warn('That picture is too large.');
              return;
            }
            setState(() => draft.avatar = cropped);
          },
        ),
        Command(
          icon: const CameraBoldDuotoneIcon(),
          label: 'Take a Photo',
          run: () async {
            final Uint8List? bytes;
            try {
              if (!await Consent.camera.fetch(context)) return;
              final chosen = await Explorer.picture(
                camera: true,
                front: true,
                limit: 2048,
                quality: 92,
              );
              bytes = chosen == null ? null : await chosen.bytes();
            } catch (_) {
              warn('Could not open that picture.');
              return;
            }
            if (bytes == null || !mounted) return;
            if (Cropper.animated(bytes)) {
              final fitted = await shrink(bytes, Courier.portrait);
              if (fitted != null) setState(() => draft.avatar = fitted);
              return;
            }
            final cropped = await Cropper.open(context, bytes);
            if (cropped == null) return;
            if (cropped.length > Courier.portrait) {
              warn('That picture is too large.');
              return;
            }
            setState(() => draft.avatar = cropped);
          },
        ),
        if (draft.avatar != null)
          Command(
            icon: const TrashBinMinimalisticBoldDuotoneIcon(),
            label: 'Remove Photo',
            destructive: true,
            run: () => setState(() => draft.avatar = null),
          ),
      ],
    );
  }

  Future<void> banner() async {
    await Sheets.actions(
      context,
      items: [
        Command(
          icon: const GalleryBoldDuotoneIcon(),
          label: 'Choose a Photo',
          run: () async {
            final Uint8List? bytes;
            try {
              final chosen = await Explorer.picture(
                camera: false,
                front: true,
                limit: 2048,
                quality: 92,
              );
              bytes = chosen == null ? null : await chosen.bytes();
            } catch (_) {
              warn('Could not open that picture.');
              return;
            }
            if (bytes == null || !mounted) return;
            if (Cropper.animated(bytes)) {
              final fitted = await shrink(bytes, Courier.banner);
              if (fitted != null) setState(() => draft.banner = fitted);
              return;
            }
            final cropped = await Cropper.open(
              context,
              bytes,
              aspect: 3,
              round: false,
              width: 960,
              title: 'Crop Banner',
            );
            if (cropped != null) setState(() => draft.banner = cropped);
          },
        ),
        if (Giphy.ready)
          Command(
            icon: const ClapperboardPlayBoldDuotoneIcon(),
            label: 'Search GIPHY',
            run: () async {
              final chosen = await Gifs.show(context);
              if (chosen == null) return;
              final fitted = await shrink(chosen.bytes, Courier.banner);
              if (fitted != null) setState(() => draft.banner = fitted);
            },
          ),
        Command(
          icon: const FolderOpenBoldDuotoneIcon(),
          label: 'GIF from Files',
          run: () async {
            try {
              final chosen = await Explorer.file(type: 'image/gif');
              if (chosen == null) return;
              final bytes = await chosen.bytes();
              if (!Cropper.animated(bytes)) {
                warn('Choose a GIF file.');
                return;
              }
              final fitted = await shrink(bytes, Courier.banner);
              if (fitted != null) setState(() => draft.banner = fitted);
            } catch (_) {
              warn('Could not open that file.');
            }
          },
        ),
        if (draft.banner != null)
          Command(
            icon: const TrashBinMinimalisticBoldDuotoneIcon(),
            label: 'Remove Banner',
            destructive: true,
            run: () => setState(() => draft.banner = null),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Edit Profile')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
          child: Form(
            key: key,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 196,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Material(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(16),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: busy ? null : banner,
                          child: Cover(
                            banner: draft.banner,
                            height: 140,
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
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Pen2BoldDuotoneIcon(
                                  size: 14,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  draft.banner == null
                                      ? 'Add Banner'
                                      : 'Edit Banner',
                                  style: Theme.of(context).textTheme.labelMedium
                                      ?.copyWith(color: Colors.white),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 16,
                        top: 88,
                        child: GestureDetector(
                          onTap: busy ? null : picture,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(5),
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.surface,
                                  shape: BoxShape.circle,
                                ),
                                child: Avatar(
                                  label: name.text.isEmpty ? '?' : name.text,
                                  image: draft.avatar,
                                  size: 96,
                                ),
                              ),
                              Positioned(
                                right: 2,
                                bottom: 2,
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
                                    size: 16,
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
                      if (busy)
                        const Positioned(
                          right: 4,
                          bottom: 12,
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                    ],
                  ),
                ),
                Text(
                  'Tap the banner or your photo to change them. Banners can be a cropped photo or an animated GIF.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Text(
                  'Display Name',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: name,
                  maxLength: Profile.names,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    hintText: 'How trustees see you',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
                Text('Status', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                TextFormField(
                  controller: mood,
                  maxLength: Profile.moods,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    hintText: 'What are you up to?',
                  ),
                ),
                const SizedBox(height: 12),
                Text('Bio', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                TextFormField(
                  controller: biography,
                  maxLength: Profile.biographies,
                  minLines: 2,
                  maxLines: 4,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText: 'A few words about you',
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Availability',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                RadioGroup<Availability>(
                  groupValue: draft.availability,
                  onChanged: (value) {
                    if (value != null) {
                      setState(() => draft.availability = value);
                    }
                  },
                  child: Column(
                    children: [
                      for (final state in Availability.values)
                        RadioListTile<Availability>(
                          value: state,
                          contentPadding: EdgeInsets.zero,
                          secondary: Glyph(availability: state),
                          title: Text(state.label),
                          subtitle: Text(state.hint),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'Only trustees receive your profile. Requests and blocked senders never see it.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: busy
                        ? null
                        : () async {
                            setState(() => busy = true);
                            draft
                              ..name = Profile.clip(name.text, Profile.names)
                              ..mood = Profile.clip(mood.text, Profile.moods)
                              ..biography = Profile.clip(
                                biography.text,
                                Profile.biographies,
                              );
                            await Courier.instance.publish(draft);
                            if (context.mounted) Navigator.pop(context);
                          },
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: busy
                          ? const SizedBox(
                              key: ValueKey('busy'),
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Save Profile', key: ValueKey('idle')),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
