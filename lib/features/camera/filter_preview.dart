import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

class FilterPreview extends StatefulWidget {
  const FilterPreview({
    super.key,
    required this.child,
    this.blur = 0,
    this.pixelCells = 0,
    this.pixelLevels = 0,
    this.scanlineGap = 0,
    this.scanlineAlpha = 0,
    this.vignette = 0,
    this.noiseAlpha = 0,
    this.colorNoise = false,
    this.glitch = false,
    this.sideways = false,
  });

  final Widget child;
  final double blur;
  /// Cuantos "pixeles" caben en el lado corto (0 = sin pixelear).
  final double pixelCells;
  final double pixelLevels;
  final double scanlineGap;
  final double scanlineAlpha;
  final double vignette;
  final double noiseAlpha;
  final bool colorNoise;
  final bool glitch;

  /// El celular esta acostado.
  final bool sideways;

  bool get animated => noiseAlpha > 0 || glitch;

  @override
  State<FilterPreview> createState() => _FilterPreviewState();
}

class _FilterPreviewState extends State<FilterPreview>
    with SingleTickerProviderStateMixin {
  final ValueNotifier<int> _frame = ValueNotifier<int>(0);
  Ticker? _ticker;
  ui.Image? _noise;
  final GlobalKey _boundary = GlobalKey();
  ui.Image? _pixels;

  @override
  void initState() {
    super.initState();
    if (widget.animated || widget.pixelCells > 0) {
      var last = -1;
      _ticker = createTicker((elapsed) {
        final tick = elapsed.inMilliseconds ~/ 66;
        if (tick == last) return;
        last = tick;
        _frame.value = tick;
        if (widget.pixelCells > 0) _grabPixels();
      })..start();
    }
    if (widget.noiseAlpha > 0) {
      _loadNoise();
    }
  }

  /// Toma la vista de la camara en chiquito para luego estirarla.
  void _grabPixels() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final object = _boundary.currentContext?.findRenderObject();
      if (object is! RenderRepaintBoundary || object.size.isEmpty) return;
      try {
        final image = object.toImageSync(
          pixelRatio: widget.pixelCells / object.size.shortestSide,
        );
        final old = _pixels;
        setState(() => _pixels = image);
        old?.dispose();
      } catch (_) {
        // Todavia no se pinta: se intenta en el siguiente cuadro.
      }
    });
  }

  Future<void> _loadNoise() async {
    final image = await _NoiseCache.get(widget.colorNoise);
    if (!mounted) return;
    setState(() => _noise = image);
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _frame.dispose();
    _pixels?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget base = widget.child;
    if (widget.pixelCells > 0) {
      final pixels = _pixels;
      base = Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(key: _boundary, child: widget.child),
          if (pixels != null)
            RawImage(
              image: pixels,
              fit: BoxFit.fill,
              filterQuality: FilterQuality.none,
            ),
        ],
      );
    }
    if (widget.blur > 0) {
      base = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(
          sigmaX: widget.blur,
          sigmaY: widget.blur,
        ),
        child: base,
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        base,
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _OverlayPainter(
                frame: _frame,
                noise: _noise,
                scanlineGap: widget.scanlineGap,
                scanlineAlpha: widget.scanlineAlpha,
                vignette: widget.vignette,
                noiseAlpha: widget.noiseAlpha,
                glitch: widget.glitch,
                sideways: widget.sideways,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _NoiseCache {
  static final Map<bool, Future<ui.Image>> _tiles = <bool, Future<ui.Image>>{};

  static Future<ui.Image> get(bool color) =>
      _tiles.putIfAbsent(color, () => _build(color));

  static Future<ui.Image> _build(bool color) {
    const size = 192;
    final rng = math.Random(color ? 7 : 3);
    final pixels = Uint8List(size * size * 4);
    for (var i = 0; i < size * size; i++) {
      final o = i * 4;
      if (color) {
        pixels[o] = rng.nextInt(256);
        pixels[o + 1] = rng.nextInt(256);
        pixels[o + 2] = rng.nextInt(256);
      } else {
        final v = rng.nextInt(256);
        pixels[o] = v;
        pixels[o + 1] = v;
        pixels[o + 2] = v;
      }
      pixels[o + 3] = 255;
    }
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      pixels,
      size,
      size,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    return completer.future;
  }
}

class _OverlayPainter extends CustomPainter {
  _OverlayPainter({
    required this.frame,
    required this.noise,
    required this.scanlineGap,
    required this.scanlineAlpha,
    required this.vignette,
    required this.noiseAlpha,
    required this.glitch,
    required this.sideways,
  }) : super(repaint: frame);

  final ValueNotifier<int> frame;
  final ui.Image? noise;
  final double scanlineGap;
  final double scanlineAlpha;
  final double vignette;
  final double noiseAlpha;
  final bool glitch;
  final bool sideways;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    final tile = noise;
    if (tile != null && noiseAlpha > 0) {
      final rng = math.Random(frame.value * 7919 + 13);
      final dx = rng.nextDouble() * tile.width;
      final dy = rng.nextDouble() * tile.height;
      final matrix = Matrix4.translationValues(-dx, -dy, 0)..scale(2.0);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = ui.ImageShader(
            tile,
            TileMode.repeated,
            TileMode.repeated,
            matrix.storage,
          )
          ..blendMode = BlendMode.overlay
          ..colorFilter = ColorFilter.mode(
            Color.fromRGBO(255, 255, 255, noiseAlpha),
            BlendMode.modulate,
          ),
      );
    }

    if (scanlineGap > 0 && scanlineAlpha > 0) {
      final path = Path();
      final length = sideways ? size.width : size.height;
      for (var p = 0.0; p < length; p += scanlineGap) {
        if (sideways) {
          path.moveTo(p, 0);
          path.lineTo(p, size.height);
        } else {
          path.moveTo(0, p);
          path.lineTo(size.width, p);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = scanlineGap / 3
          ..color = Color.fromRGBO(0, 0, 0, scanlineAlpha),
      );
    }

    if (glitch) {
      final rng = math.Random((frame.value ~/ 2) * 104729 + 5);
      final count = 5 + rng.nextInt(6);
      for (var i = 0; i < count; i++) {
        final y = rng.nextDouble() * size.height;
        final x = rng.nextDouble() * size.width;
        final w = size.width * (0.04 + rng.nextDouble() * 0.14);
        final h = 1.5 + rng.nextDouble() * 1.5;
        final pick = rng.nextInt(5);
        final color = pick == 0
            ? const Color(0xB3FF77FF)
            : pick == 1
                ? const Color(0xB377FFFF)
                : const Color(0xCCFFFFFF);
        final bar = sideways
            ? Rect.fromLTWH(x, y, h, size.height * w / size.width)
            : Rect.fromLTWH(x, y, w, h);
        canvas.drawRect(bar, Paint()..color = color);
      }
    }

    if (vignette > 0) {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            radius: 0.95,
            colors: [
              const Color(0x00000000),
              Color.fromRGBO(0, 0, 0, vignette),
            ],
            stops: const [0.55, 1.0],
          ).createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(_OverlayPainter old) =>
      old.noise != noise ||
      old.scanlineGap != scanlineGap ||
      old.scanlineAlpha != scanlineAlpha ||
      old.vignette != vignette ||
      old.noiseAlpha != noiseAlpha ||
      old.glitch != glitch ||
      old.sideways != sideways;
}