import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/clapperboard_play.dart';
import 'package:flutter_solar_icons/bold_duotone/cloud_off.dart';
import 'package:flutter_solar_icons/bold_duotone/gallery_x.dart';
import 'package:flutter_solar_icons/bold_duotone/key_minimalistic_2.dart';
import 'package:flutter_solar_icons/bold_duotone/magnifier_x.dart';
import 'package:zephyron/services/transport/enums.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/transport/web.dart';
import 'package:zephyron/widgets/frame/sheet.dart';
import 'package:zephyron/widgets/frame/sign.dart';

typedef Picked = ({Uint8List bytes, Gif gif});

class Gifs extends StatefulWidget {
  const Gifs({super.key});

  static Future<Picked?> show(BuildContext context) {
    return showModalBottomSheet<Picked>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const Gifs(),
    );
  }

  @override
  State<Gifs> createState() => _Gifs();
}

class _Gifs extends State<Gifs> {
  final TextEditingController search = TextEditingController();
  final ScrollController scroll = ScrollController();
  final List<Gif> results = [];
  Timer? debounce;
  bool loading = false;
  bool done = false;
  String? error;
  String? busy;
  int request = 0;

  @override
  void initState() {
    super.initState();
    scroll.addListener(() {
      if (scroll.position.extentAfter < 600) more();
    });
    if (Giphy.ready) more(reset: true);
  }

  @override
  void dispose() {
    debounce?.cancel();
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> more({bool reset = false}) async {
    if (!reset && (loading || done)) return;
    final token = ++request;
    setState(() {
      loading = true;
      error = null;
      if (reset) {
        results.clear();
        done = false;
      }
    });
    try {
      final page = await Giphy.query(
        search.text.trim(),
        results.length,
        Courier.instance.preferences.rating,
      );
      if (!mounted || token != request) return;
      setState(() {
        results.addAll(page);
        done = page.length < Giphy.page;
        loading = false;
      });
    } catch (_) {
      if (!mounted || token != request) return;
      setState(() {
        loading = false;
        error = Courier.instance.reach.value == Reach.online
            ? 'GIPHY could not be reached over Tor. Pull to retry.'
            : 'Waiting for Tor before GIFs can load.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height * 0.82;

    Widget body;
    if (!Giphy.ready) {
      body = Notice(
        icon: const KeyMinimalistic2BoldDuotoneIcon(),
        title: 'GIPHY key missing',
        text:
            'Add GIPHY_API_KEY to .env and build with --dart-define-from-file=.env to enable GIFs.',
      );
    } else if (results.isEmpty && error != null) {
      body = Notice(
        icon: const CloudOffBoldDuotoneIcon(),
        title: 'No GIFs right now',
        text: error!,
        action: TextButton(
          onPressed: () => more(reset: true),
          child: const Text('Retry'),
        ),
      );
    } else if (results.isEmpty && loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (results.isEmpty) {
      body = Notice(
        icon: const MagnifierXBoldDuotoneIcon(),
        title: 'Nothing found',
        text: 'Try a different search.',
      );
    } else {
      body = GridView.builder(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.25,
        ),
        itemCount: results.length + (loading ? 2 : 0),
        itemBuilder: (context, index) {
          if (index >= results.length) {
            return Container(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
              ),
            );
          }
          final gif = results[index];
          return GestureDetector(
            onTap: () async {
              if (busy != null) return;
              setState(() => busy = gif.id);
              try {
                final bytes = await Web.fetch(gif.full);
                if (context.mounted) {
                  Navigator.pop<Picked>(context, (bytes: bytes, gif: gif));
                }
              } catch (_) {
                if (!context.mounted) return;
                setState(() => busy = null);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    behavior: SnackBarBehavior.floating,
                    content: Text('That GIF failed to download. Try another.'),
                  ),
                );
              }
            },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Photo(link: gif.preview),
                  if (busy == gif.id)
                    Container(
                      color: Colors.black45,
                      alignment: Alignment.center,
                      child: const CircularProgressIndicator(
                        color: Colors.white,
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      );
    }

    return SizedBox(
      height: height,
      child: Column(
        children: [
          const SizedBox(height: 12),
          Sheets.handle(context),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: TextField(
              controller: search,
              enabled: Giphy.ready,
              decoration: InputDecoration(
                hintText: 'Search GIPHY…',
                prefixIcon: const Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: ClapperboardPlayBoldDuotoneIcon(),
                ),
              ),
              onChanged: (_) {
                debounce?.cancel();
                debounce = Timer(
                  const Duration(milliseconds: 450),
                  () => more(reset: true),
                );
              },
            ),
          ),
          Expanded(child: body),
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              'Powered by GIPHY · loaded over Tor',
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class Photo extends StatefulWidget {
  final Uri link;
  final BoxFit fit;

  const Photo({super.key, required this.link, this.fit = BoxFit.cover});

  @override
  State<Photo> createState() => _Photo();
}

class _Photo extends State<Photo> {
  late Future<Uint8List> bytes = Web.fetch(widget.link);

  @override
  void didUpdateWidget(Photo previous) {
    super.didUpdateWidget(previous);
    if (previous.link != widget.link) bytes = Web.fetch(widget.link);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: bytes,
      builder: (context, snapshot) {
        final data = snapshot.data;
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: data != null
              ? Image.memory(
                  data,
                  key: const ValueKey('image'),
                  fit: widget.fit,
                  gaplessPlayback: true,
                )
              : Container(
                  key: const ValueKey('wait'),
                  color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  alignment: Alignment.center,
                  child: snapshot.hasError
                      ? GalleryXBoldDuotoneIcon(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        )
                      : null,
                ),
        );
      },
    );
  }
}

class Notice extends StatelessWidget {
  final Widget icon;
  final String title;
  final String text;
  final Widget? action;

  const Notice({
    super.key,
    required this.icon,
    required this.title,
    required this.text,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Sign(
              icon,
              size: 40,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            if (action != null) ...[const SizedBox(height: 8), action!],
          ],
        ),
      ),
    );
  }
}
