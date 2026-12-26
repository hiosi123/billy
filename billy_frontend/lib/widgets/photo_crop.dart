import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// 사진에서 숫자가 적힌 자리만 크게 — 누르면 사진 전체. [box] 는 사진 크기에 대한 비율(0~1).
class PhotoCrop extends StatefulWidget {
  final String url;
  final Rect box;
  final String label;
  final VoidCallback onTap;
  const PhotoCrop({super.key, required this.url, required this.box, required this.label, required this.onTap});

  static const height = 112.0;

  /// [view] 모양으로 잘라 낼 사진 속 자리. 옆 칸과 위아래 줄이 조금 보여 어디인지 알 수 있게 넉넉히 잡는다.
  static Rect source(Size image, Rect box, Size view) {
    final b = Rect.fromLTWH(box.left * image.width, box.top * image.height, box.width * image.width, box.height * image.height);
    final aspect = view.width / view.height;
    var w = math.max(b.width * 1.5, b.height * 2 * aspect);
    w = math.min(w, math.min(image.width, image.height * aspect));
    final h = w / aspect;
    return Rect.fromLTWH((b.center.dx - w / 2).clamp(0.0, image.width - w), (b.center.dy - h / 2).clamp(0.0, image.height - h), w, h);
  }

  @override
  State<PhotoCrop> createState() => _PhotoCropState();
}

class _PhotoCropState extends State<PhotoCrop> {
  ImageStream? _stream;
  ImageInfo? _image;
  bool _failed = false;
  late final _listener = ImageStreamListener(
    (info, _) => setState(() {
      _image?.dispose();
      _image = info;
    }),
    onError: (_, _) => setState(() => _failed = true),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant PhotoCrop old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _resolve();
  }

  void _resolve() {
    final next = NetworkImage(widget.url).resolve(createLocalImageConfiguration(context));
    if (next.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = next..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: widget.label,
        child: Material(
          color: BillyColors.surfaceAlt,
          borderRadius: BorderRadius.circular(BillyRadius.sm),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            child: SizedBox(
              height: PhotoCrop.height,
              width: double.infinity,
              child: _image != null
                  ? CustomPaint(painter: _CropPainter(_image!.image, widget.box))
                  : Center(child: Text(_failed ? '사진을 열지 못했습니다' : '', style: BillyText.caption)),
            ),
          ),
        ),
      );
}

class _CropPainter extends CustomPainter {
  final ui.Image image;
  final Rect box;
  _CropPainter(this.image, this.box);

  @override
  void paint(Canvas canvas, Size size) {
    final from = PhotoCrop.source(Size(image.width.toDouble(), image.height.toDouble()), box, size);
    canvas.drawImageRect(image, from, Offset.zero & size, Paint()..filterQuality = FilterQuality.medium);
    final k = size.width / from.width;
    final mark = Rect.fromLTWH((box.left * image.width - from.left) * k, (box.top * image.height - from.top) * k, box.width * image.width * k, box.height * image.height * k);
    canvas.drawRRect(
      RRect.fromRectAndRadius(mark.inflate(4), const Radius.circular(BillyRadius.sm)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = BillyColors.warning,
    );
  }

  @override
  bool shouldRepaint(_CropPainter old) => old.image != image || old.box != box;
}
