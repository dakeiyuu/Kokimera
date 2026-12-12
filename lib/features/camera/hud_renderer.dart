import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:kokimera_v1/core/theme/osd_theme.dart';

class HudSnapshot {
  const HudSnapshot({
    required this.recording,
    required this.blinkOn,
    required this.elapsed,
    required this.clock,
    required this.date,
    required this.batteryLevel,
  });

  final bool recording;
  final bool blinkOn;
  final Duration elapsed;
  final DateTime clock;
  final DateTime date;
  final int batteryLevel;

  int get batteryBlocks => batteryLevel <= 0
      ? 0
      : (batteryLevel / 25).ceil().clamp(1, 4).toInt();

  bool get lowBattery => batteryBlocks <= 1;

  String get clockText => DateFormat('hh:mm a', 'en_US').format(clock);

  String get dateText =>
      DateFormat('MMM dd yyyy', 'en_US').format(date).toUpperCase();

  String get elapsedText {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(elapsed.inHours)}:${two(elapsed.inMinutes % 60)}:'
        '${two(elapsed.inSeconds % 60)}';
  }
}

class HudSource {
  const HudSource({
    required this.startedAt,
    required this.batteryLevel,
    this.dateOverride,
  });

  final DateTime startedAt;
  final int batteryLevel;
  final DateTime? dateOverride;

  HudSnapshot at(int second) {
    final clock = startedAt.add(Duration(seconds: second));
    return HudSnapshot(
      recording: true,
      blinkOn: second.isEven,
      elapsed: Duration(seconds: second),
      clock: clock,
      date: dateOverride ?? clock,
      batteryLevel: batteryLevel,
    );
  }
}

class HudFramePainter extends CustomPainter {
  const HudFramePainter({required this.inset});

  final EdgeInsets inset;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTRB(
      inset.left,
      inset.top,
      size.width - inset.right,
      size.height - inset.bottom,
    );
    const arm = 26.0;

    void corners(Paint p, Offset shift) {
      final r = rect.shift(shift);
      canvas.drawLine(r.topLeft, r.topLeft + const Offset(arm, 0), p);
      canvas.drawLine(r.topLeft, r.topLeft + const Offset(0, arm), p);
      canvas.drawLine(r.topRight, r.topRight + const Offset(-arm, 0), p);
      canvas.drawLine(r.topRight, r.topRight + const Offset(0, arm), p);
      canvas.drawLine(r.bottomLeft, r.bottomLeft + const Offset(arm, 0), p);
      canvas.drawLine(r.bottomLeft, r.bottomLeft + const Offset(0, -arm), p);
      canvas.drawLine(r.bottomRight, r.bottomRight + const Offset(-arm, 0), p);
      canvas.drawLine(r.bottomRight, r.bottomRight + const Offset(0, -arm), p);
    }

    Paint stroke(Color c) => Paint()
      ..color = c
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.square
      ..isAntiAlias = false;

    corners(stroke(Colors.black), const Offset(1.5, 1.5));
    corners(stroke(OsdColors.osdWhite), Offset.zero);
  }

  @override
  bool shouldRepaint(HudFramePainter old) => old.inset != inset;
}

class HudBatteryPainter extends CustomPainter {
  const HudBatteryPainter({required this.blocks, required this.color});

  final int blocks;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    void draw(Color c, Offset o) {
      final stroke = Paint()
        ..color = c
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..isAntiAlias = false;
      final fill = Paint()
        ..color = c
        ..style = PaintingStyle.fill
        ..isAntiAlias = false;

      canvas.drawRect(const Rect.fromLTWH(1, 1, 28, 14).shift(o), stroke);
      canvas.drawRect(const Rect.fromLTWH(30, 5, 3, 6).shift(o), fill);
      for (var i = 0; i < blocks; i++) {
        canvas.drawRect(Rect.fromLTWH(4.0 + i * 6, 4, 5, 8).shift(o), fill);
      }
    }

    draw(Colors.black, const Offset(1.5, 1.5));
    draw(color, Offset.zero);
  }

  @override
  bool shouldRepaint(HudBatteryPainter old) =>
      old.blocks != blocks || old.color != color;
}

class HudRenderer {
  HudRenderer._();

  static const double _designShortSide = 392;
  static const double _frameInset = 18;
  static const double _sideGap = 32;
  static const double _textTop = _frameInset + 14;
  static const double _bottomGap = 30;

  static bool _fontsReady = false;

  static Future<void> _prepare() async {
    if (_fontsReady) return;
    try {
      await GoogleFonts.pendingFonts([
        OsdText.style(size: 30),
        OsdText.style(size: 28),
      ]);
    } catch (_) {
    }
    _fontsReady = true;
  }

  static Future<Uint8List?> png(
    int width,
    int height,
    HudSnapshot snapshot,
  ) async {
    if (width <= 0 || height <= 0) return null;
    await _prepare();

    final scale = math.min(width, height) / _designShortSide;
    final design = Size(width / scale, height / scale);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(scale, scale);
    _paintHud(canvas, design, snapshot);
    final picture = recorder.endRecording();

    try {
      final image = await picture.toImage(width, height);
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data?.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    } catch (_) {
      return null;
    } finally {
      picture.dispose();
    }
  }

  static double _draw(
    Canvas canvas,
    String text,
    TextStyle style,
    Offset anchor, {
    bool alignRight = false,
    bool alignBottom = false,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: ui.TextDirection.ltr,
    )..layout();
    final dx = alignRight ? anchor.dx - painter.width : anchor.dx;
    final dy = alignBottom ? anchor.dy - painter.height : anchor.dy;
    painter.paint(canvas, Offset(dx, dy));
    return painter.height;
  }

  static void _paintHud(Canvas canvas, Size size, HudSnapshot snap) {
    const HudFramePainter(inset: EdgeInsets.all(_frameInset))
        .paint(canvas, size);

    if (snap.recording) {
      if (snap.blinkOn) {
        const dot = Offset(_sideGap + 7, _textTop + 15);
        canvas.drawCircle(
          dot + const Offset(1.5, 1.5),
          7,
          Paint()..color = Colors.black,
        );
        canvas.drawCircle(dot, 7, Paint()..color = OsdColors.recRed);
        _draw(
          canvas,
          'REC',
          OsdText.style(size: 30, color: OsdColors.recRed),
          const Offset(_sideGap + 22, _textTop),
        );
      }
    } else {
      _draw(
        canvas,
        'STBY',
        OsdText.style(size: 30),
        const Offset(_sideGap, _textTop),
      );
    }
    _draw(
      canvas,
      snap.elapsedText,
      OsdText.style(size: 28),
      const Offset(_sideGap, _textTop + 34),
    );

    final batteryColor = snap.lowBattery && snap.blinkOn
        ? OsdColors.recRed
        : OsdColors.osdWhite;
    canvas.save();
    canvas.translate(size.width - _sideGap - 35, _textTop);
    HudBatteryPainter(blocks: snap.batteryBlocks, color: batteryColor)
        .paint(canvas, const Size(35, 17));
    canvas.restore();
    _draw(
      canvas,
      'SP',
      OsdText.style(size: 28),
      Offset(size.width - _sideGap, _textTop + 23),
      alignRight: true,
    );

    final right = size.width - _sideGap;
    final bottom = size.height - _bottomGap;
    final dateHeight = _draw(
      canvas,
      snap.dateText,
      OsdText.style(size: 30),
      Offset(right, bottom),
      alignRight: true,
      alignBottom: true,
    );
    _draw(
      canvas,
      snap.clockText,
      OsdText.style(size: 30),
      Offset(right, bottom - dateHeight - 2),
      alignRight: true,
      alignBottom: true,
    );
  }
}