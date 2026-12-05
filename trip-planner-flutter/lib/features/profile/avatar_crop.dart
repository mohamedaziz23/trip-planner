import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerScrollEvent, PointerSignalEvent;
import 'package:material_ui/material_ui.dart';

import '../../core/ui/theme.dart';

/// Size (px) of the stored avatar, like the PWA (`AvatarEditor.tsx`: 256 x 256).
const avatarSize = 256;
const minAvatarZoom = 1.0;
const maxAvatarZoom = 4.0;

/// Pure geometry of the square crop.
///
/// The photo covers a square viewport of [viewport] px: at zoom 1 its short side exactly fits the
/// viewport; zooming enlarges it. [offset] is how far the photo centre is moved from the viewport
/// centre (in viewport pixels).
class AvatarCrop {
  const AvatarCrop({required this.imageWidth, required this.imageHeight, required this.viewport, this.zoom = 1, this.offset = Offset.zero});

  final double imageWidth;
  final double imageHeight;
  final double viewport;
  final double zoom;
  final Offset offset;

  /// Pixels of the viewport per pixel of the photo.
  double get scale => viewport / math.min(imageWidth, imageHeight) * zoom;

  /// The photo must always cover the whole viewport: clamps [value] to that.
  Offset clampOffset(Offset value) {
    final maxX = math.max(0.0, (imageWidth * scale - viewport) / 2);
    final maxY = math.max(0.0, (imageHeight * scale - viewport) / 2);
    return Offset(value.dx.clamp(-maxX, maxX).toDouble(), value.dy.clamp(-maxY, maxY).toDouble());
  }

  AvatarCrop copyWith({double? zoom, Offset? offset}) {
    final z = (zoom ?? this.zoom).clamp(minAvatarZoom, maxAvatarZoom).toDouble();
    final next = AvatarCrop(imageWidth: imageWidth, imageHeight: imageHeight, viewport: viewport, zoom: z, offset: offset ?? this.offset);
    return AvatarCrop(imageWidth: imageWidth, imageHeight: imageHeight, viewport: viewport, zoom: z, offset: next.clampOffset(next.offset));
  }

  /// The part of the photo (in photo pixels) that is visible in the viewport.
  Rect get sourceRect {
    final o = clampOffset(offset);
    final s = scale;
    final side = viewport / s;
    final left = (imageWidth * s / 2 - viewport / 2 - o.dx) / s;
    final top = (imageHeight * s / 2 - viewport / 2 - o.dy) / s;
    return Rect.fromLTWH(left, top, side, side);
  }
}

/// Crops [image] to [crop] and resizes it to [avatarSize] x [avatarSize]. Returns PNG bytes.
Future<Uint8List> renderAvatar(ui.Image image, AvatarCrop crop) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawImageRect(
    image,
    crop.sourceRect,
    Rect.fromLTWH(0, 0, avatarSize.toDouble(), avatarSize.toDouble()),
    Paint()..filterQuality = FilterQuality.high,
  );
  final out = await recorder.endRecording().toImage(avatarSize, avatarSize);
  final data = await out.toByteData(format: ui.ImageByteFormat.png);
  out.dispose();
  if (data == null) throw StateError('Could not process the image');
  return data.buffer.asUint8List();
}

/// Decodes the bytes of a picked photo. Throws when it is not an image the engine can read.
Future<ui.Image> decodeAvatarSource(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// Dialog with the photo, a round mask, drag + zoom (slider, pinch or mouse wheel).
/// Returns the cropped PNG, or null when cancelled.
Future<Uint8List?> showAvatarCropDialog(BuildContext context, ui.Image image) =>
    showDialog<Uint8List>(context: context, barrierDismissible: false, builder: (_) => _AvatarCropDialog(image: image));

class _AvatarCropDialog extends StatefulWidget {
  const _AvatarCropDialog({required this.image});

  final ui.Image image;

  @override
  State<_AvatarCropDialog> createState() => _AvatarCropDialogState();
}

class _AvatarCropDialogState extends State<_AvatarCropDialog> {
  AvatarCrop? _crop;
  double _startZoom = 1;
  bool _saving = false;
  double _viewport = 280;

  AvatarCrop _initial(double viewport) => AvatarCrop(imageWidth: widget.image.width.toDouble(), imageHeight: widget.image.height.toDouble(), viewport: viewport);

  Future<void> _save(AvatarCrop crop) async {
    setState(() => _saving = true);
    try {
      final bytes = await renderAvatar(widget.image, crop);
      if (mounted) Navigator.of(context).pop(bytes);
    } catch (_) {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context).width;
    final viewport = math.min(300.0, screen - 96).clamp(180.0, 300.0);
    // the viewport only changes when the window is resized: keep the same framing
    var crop = _crop ?? _initial(viewport);
    if (crop.viewport != viewport) crop = _initial(viewport).copyWith(zoom: crop.zoom);
    _viewport = viewport;
    _crop = crop;
    return AlertDialog(
      title: const Text('Adjust your photo'),
      content: SizedBox(
        width: viewport,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Listener(
            onPointerSignal: (PointerSignalEvent e) {
              if (e is PointerScrollEvent) setState(() => _crop = crop.copyWith(zoom: crop.zoom - e.scrollDelta.dy / 400));
            },
            child: GestureDetector(
              onScaleStart: (_) => _startZoom = _crop!.zoom,
              onScaleUpdate: (d) => setState(() {
                final c = _crop!;
                final zoomed = c.copyWith(zoom: _startZoom * d.scale);
                _crop = zoomed.copyWith(offset: zoomed.offset + d.focalPointDelta);
              }),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: CustomPaint(
                  size: Size.square(_viewport),
                  painter: _CropPainter(widget.image, crop),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(children: [
            const Icon(Icons.zoom_out, size: 20, color: muted),
            Expanded(
              child: Slider(
                min: minAvatarZoom,
                max: maxAvatarZoom,
                value: crop.zoom,
                onChanged: _saving ? null : (v) => setState(() => _crop = crop.copyWith(zoom: v)),
              ),
            ),
            const Icon(Icons.zoom_in, size: 20, color: muted),
          ]),
          const Text('Drag to move, pinch or use the slider to zoom.', style: TextStyle(color: muted, fontSize: 12.5), textAlign: TextAlign.center),
        ]),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: _saving ? null : () => _save(crop),
          child: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Save photo'),
        ),
      ],
    );
  }
}

/// Draws exactly the area that will be saved, with the outside of the circle dimmed.
class _CropPainter extends CustomPainter {
  _CropPainter(this.image, this.crop);

  final ui.Image image;
  final AvatarCrop crop;

  @override
  void paint(Canvas canvas, Size size) {
    final dst = Offset.zero & size;
    canvas.drawImageRect(image, crop.sourceRect, dst, Paint()..filterQuality = FilterQuality.medium);
    final mask = Path.combine(PathOperation.difference, Path()..addRect(dst), Path()..addOval(dst.deflate(4)));
    canvas.drawPath(mask, Paint()..color = Colors.black.withValues(alpha: 0.5));
    canvas.drawOval(dst.deflate(4), Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = Colors.white);
  }

  @override
  bool shouldRepaint(_CropPainter old) => old.crop.zoom != crop.zoom || old.crop.offset != crop.offset || old.image != image || old.crop.viewport != crop.viewport;
}
