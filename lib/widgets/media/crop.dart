import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/gallery_minimalistic.dart';
import 'package:flutter_solar_icons/bold_duotone/gallery_wide.dart';
import 'package:flutter_solar_icons/linear/close.dart';
import 'package:image/image.dart' as img;

class Cropper extends StatefulWidget {
  final Uint8List bytes;

  final double aspect;

  final bool round;

  final int width;

  final String title;

  const Cropper({
    super.key,
    required this.bytes,
    this.aspect = 1,
    this.round = true,
    this.width = 512,
    this.title = 'Crop Photo',
  });

  static Future<Uint8List?> open(
    BuildContext context,
    Uint8List bytes, {
    double aspect = 1,
    bool round = true,
    int width = 512,
    String title = 'Crop Photo',
  }) {
    return Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => Cropper(
          bytes: bytes,
          aspect: aspect,
          round: round,
          width: width,
          title: title,
        ),
      ),
    );
  }

  static Uint8List crop(Uint8List bytes, Rect box, int width, double aspect) {
    final data = img.decodeImage(bytes);
    if (data == null) throw const FormatException('Unreadable picture');
    final rotation = img.bakeOrientation(data);
    final left = box.left.round().clamp(0, rotation.width - 1);
    final top = box.top.round().clamp(0, rotation.height - 1);
    final cropped = img.copyCrop(
      rotation,
      x: left,
      y: top,
      width: box.width.round().clamp(1, rotation.width - left),
      height: box.height.round().clamp(1, rotation.height - top),
    );
    return img.encodeJpg(
      img.copyResize(
        cropped,
        width: width,
        height: (width / aspect).round(),
        interpolation: img.Interpolation.average,
      ),
      quality: 85,
    );
  }

  static Uint8List? shrink(Uint8List bytes, int limit) {
    if (bytes.length <= limit) return bytes;
    final animation = img.decodeGif(bytes);
    if (animation == null) return null;
    for (final width in [480, 400, 320, 240, 180]) {
      if (width >= animation.width) continue;
      final encoded = img.encodeGif(
        img.copyResize(
          animation,
          width: width,
          interpolation: img.Interpolation.average,
        ),
        samplingFactor: 20,
      );
      if (encoded.length <= limit) return encoded;
    }
    return null;
  }

  static bool animated(Uint8List bytes) =>
      bytes.length > 6 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46;

  @override
  State<Cropper> createState() => _Cropper();
}

class _Cropper extends State<Cropper> {
  ui.Image? picture;
  double zoom = 1;
  Offset shift = Offset.zero;
  double handle = 1;
  Offset anchor = Offset.zero;
  Offset hold = Offset.zero;
  Size frame = Size.zero;
  bool busy = false;

  static const double limit = 5;

  @override
  void initState() {
    super.initState();
    decodeImageFromList(widget.bytes).then((image) {
      if (mounted) setState(() => picture = image);
    });
  }

  @override
  void dispose() {
    picture?.dispose();
    super.dispose();
  }

  double scale(Size frame) {
    final image = picture!;
    return math.max(frame.width / image.width, frame.height / image.height) *
        zoom;
  }

  Offset fit(Offset offset, Size frame) {
    final image = picture!;
    final ratio = scale(frame);
    final across = math.max(0.0, (image.width * ratio - frame.width) / 2);
    final pressed = math.max(0.0, (image.height * ratio - frame.height) / 2);
    return Offset(
      offset.dx.clamp(-across, across),
      offset.dy.clamp(-pressed, pressed),
    );
  }

  Future<void> done() async {
    final image = picture;
    if (image == null || busy) return;
    setState(() => busy = true);
    final ratio = scale(frame);
    final box = Rect.fromLTWH(
      ((image.width * ratio - frame.width) / 2 - shift.dx) / ratio,
      ((image.height * ratio - frame.height) / 2 - shift.dy) / ratio,
      frame.width / ratio,
      frame.height / ratio,
    );
    final bytes = widget.bytes;
    final width = widget.width;
    final aspect = widget.aspect;
    try {
      final result = await Isolate.run(
        () => Cropper.crop(bytes, box, width, aspect),
      );
      if (mounted) Navigator.of(context).pop(result);
    } catch (_) {
      if (!mounted) return;
      setState(() => busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not crop that picture.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF0E0E10);

    return Scaffold(
      backgroundColor: ink,
      appBar: AppBar(
        backgroundColor: ink,
        foregroundColor: Colors.white,
        shape: const Border(),
        title: Text(
          widget.title,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(color: Colors.white),
        ),
        leading: IconButton(
          tooltip: 'Cancel',
          icon: const CloseLinearIcon(color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(72, 40)),
              onPressed: picture == null || busy ? null : done,
              child: busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Apply'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final image = picture;
                  if (image == null) {
                    return const Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    );
                  }
                  var width = box.maxWidth - 48;
                  var height = width / widget.aspect;
                  if (height > box.maxHeight - 48) {
                    height = box.maxHeight - 48;
                    width = height * widget.aspect;
                  }
                  frame = Size(width, height);
                  final ratio = scale(frame);
                  final visible = Size(
                    image.width * ratio,
                    image.height * ratio,
                  );
                  final center = Offset(box.maxWidth / 2, box.maxHeight / 2);
                  final gap = Rect.fromCenter(
                    center: center,
                    width: width,
                    height: height,
                  );

                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onScaleStart: (detail) {
                      handle = zoom;
                      anchor = detail.focalPoint;
                      hold = shift;
                    },
                    onScaleUpdate: (detail) => setState(() {
                      zoom = (handle * detail.scale).clamp(1.0, limit);
                      shift = fit(hold + detail.focalPoint - anchor, frame);
                    }),
                    child: Stack(
                      children: [
                        Positioned(
                          left: center.dx + shift.dx - visible.width / 2,
                          top: center.dy + shift.dy - visible.height / 2,
                          width: visible.width,
                          height: visible.height,
                          child: RawImage(image: image, fit: BoxFit.fill),
                        ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: Mask(
                                gap: gap,
                                round: widget.round,
                                shade: ink.withValues(alpha: 0.72),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: Column(
                children: [
                  Row(
                    children: [
                      const GalleryMinimalisticBoldDuotoneIcon(
                        color: Colors.white70,
                        size: 20,
                      ),
                      Expanded(
                        child: Slider(
                          value: zoom,
                          min: 1,
                          max: limit,
                          activeColor: Theme.of(context).colorScheme.primary,
                          inactiveColor: Colors.white24,
                          onChanged: picture == null
                              ? null
                              : (value) => setState(() {
                                  zoom = value;
                                  shift = fit(shift, frame);
                                }),
                        ),
                      ),
                      const GalleryWideBoldDuotoneIcon(
                        color: Colors.white70,
                        size: 24,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Drag to move · Pinch to zoom',
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: Colors.white60),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class Mask extends CustomPainter {
  final Rect gap;
  final bool round;
  final Color shade;

  const Mask({required this.gap, required this.round, required this.shade});

  @override
  void paint(Canvas canvas, Size size) {
    final shape = round
        ? (Path()..addOval(gap))
        : (Path()..addRRect(
            RRect.fromRectAndRadius(gap, const Radius.circular(16)),
          ));
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        shape,
      ),
      Paint()..color = shade,
    );
    canvas.drawPath(
      shape,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(Mask previous) =>
      previous.gap != gap || previous.round != round || previous.shade != shade;
}
