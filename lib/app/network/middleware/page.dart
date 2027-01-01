import 'dart:async';
import 'package:flutter/material.dart';
import 'package:zephyron/services/transport/atlas.dart';
import 'package:zephyron/widgets/frame/panel.dart';

class Middleware extends StatefulWidget {
  final Atlas? atlas;

  const Middleware({super.key, this.atlas});

  @override
  State<Middleware> createState() => _Middleware();
}

class _Middleware extends State<Middleware> {
  late final Atlas atlas = widget.atlas ?? Atlas.instance;

  @override
  void initState() {
    super.initState();
    atlas.addListener(update);
    unawaited(atlas.fetch());
  }

  void update() {
    if (atlas.ready && mounted) leave();
  }

  void leave() {
    atlas.removeListener(update);
    final navigator = Navigator.of(context);
    navigator.canPop()
        ? navigator.pop()
        : navigator.pushReplacementNamed('/network');
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: atlas,
      builder: (context, _) => Panel(
        image: 'map',
        title: atlas.trouble == null
            ? 'Downloading the map'
            : 'The map did not arrive',
        text:
            atlas.trouble ??
            'You can leave this page. The download goes on while the app is '
                'open, and picks up where it stopped if it is interrupted.',
        actions: [
          if (atlas.trouble != null) ...[
            TextButton(onPressed: leave, child: const Text('Not now')),
            const SizedBox(height: 8),
            ElevatedButton(
              onPressed: () => unawaited(atlas.fetch()),
              child: const Text('Try again'),
            ),
          ] else ...[
            Text(
              atlas.whole == 0
                  ? 'Looking for the map'
                  : '${Atlas.size(atlas.done)} of ${Atlas.size(atlas.whole)}',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: atlas.whole == 0
                  ? null
                  : (atlas.done / atlas.whole).clamp(0.0, 1.0),
              minHeight: 8,
              borderRadius: BorderRadius.circular(4),
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: () {
                unawaited(atlas.stop());
                leave();
              },
              child: const Text('Pause'),
            ),
            const SizedBox(height: 8),
            ElevatedButton(
              onPressed: leave,
              child: const Text('Keep using the app'),
            ),
          ],
        ],
      ),
    );
  }

  @override
  void dispose() {
    atlas.removeListener(update);
    super.dispose();
  }
}
