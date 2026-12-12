import 'dart:async';
import 'dart:math' as math;

import 'package:battery_plus/battery_plus.dart';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:kokimera_v1/core/theme/osd_theme.dart';
import 'package:kokimera_v1/features/camera/camera_service.dart';
import 'package:kokimera_v1/features/camera/hud_renderer.dart';
import 'package:kokimera_v1/features/camera/view_filter.dart';
import 'package:kokimera_v1/services/device_tilt.dart';
import 'package:provider/provider.dart';

class ViewfinderScreen extends StatefulWidget {
  const ViewfinderScreen({super.key});

  @override
  State<ViewfinderScreen> createState() => _ViewfinderScreenState();
}

class _ViewfinderScreenState extends State<ViewfinderScreen>
    with WidgetsBindingObserver {
  static const double _barContentHeight = 112;

  DateTime? _dateOverride;
  bool _photoLit = false;
  final DeviceTilt _tilt = DeviceTilt();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tilt.addListener(_onTilt);
    _tilt.start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tilt.removeListener(_onTilt);
    _tilt.dispose();
    super.dispose();
  }

  void _onTilt() {
    if (!mounted) return;
    context.read<CameraService>().quarter = _tilt.quarterTurns;
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final service = context.read<CameraService>();
    if (state == AppLifecycleState.inactive) {
      service.pause();
    } else if (state == AppLifecycleState.resumed) {
      service.resume();
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    final recording = context.read<CameraService>().isRecording;
    final padBottom = MediaQuery.of(context).padding.bottom;
    final bottom =
        recording ? 112 + padBottom : _barContentHeight + padBottom + 12;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: OsdColors.plastic,
          elevation: 0,
          shape: const RoundedRectangleBorder(),
          margin: EdgeInsets.fromLTRB(16, 0, 16, bottom),
          duration: const Duration(seconds: 2),
          content: Text(msg, style: OsdText.button(size: 20)),
        ),
      );
  }

  Future<void> _onShutter(CameraService s) async {
    if (s.mode == CaptureMode.photo) {
      final path = await s.takePhoto();
      _toast(path != null ? 'PHOTO SAVED' : (s.error ?? 'ERROR'));
    } else {
      final wasRecording = s.isRecording;
      final path = await s.toggleRecording();
      if (wasRecording) {
        if (path == null) {
          _toast(s.error ?? 'ERROR');
        } else {
          final clips = s.clipsSaved;
          _toast(clips > 1 ? 'VIDEO SAVED ($clips CLIPS)' : 'VIDEO SAVED');
        }
      } else if (s.error != null) {
        _toast(s.error!);
      }
    }
  }

  void _pulsePhotoLed() {
    setState(() => _photoLit = true);
    Future<void>.delayed(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _photoLit = false);
    });
  }

  Future<void> _onSnapWhileRecording(CameraService s) async {
    _pulsePhotoLed();
    final path = await s.takePhoto();
    _toast(path != null ? 'PHOTO SAVED' : (s.error ?? 'ERROR'));
  }

  Future<void> _onFlash(CameraService s) async {
    await s.cycleTorch();
    final level = s.torchLevel;
    if (level == 0) {
      _toast('FLASH OFF');
    } else if (s.torchGraded) {
      _toast('FLASH $level');
    } else {
      _toast('FLASH ON');
    }
  }

  Future<void> _onFlip(CameraService s) async {
    final wasRecording = s.isRecording;
    await s.switchCamera();
    if (wasRecording) {
      _toast(s.error ?? (s.isRecording ? 'NEW CLIP' : 'ERROR'));
    }
  }

  Future<void> _editDate() async {
    final result = await showDialog<_DateResult>(
      context: context,
      builder: (_) => _DateDialog(initial: _dateOverride ?? DateTime.now()),
    );
    if (result == null || !mounted) return;
    setState(() => _dateOverride = result.date);
    context.read<CameraService>().setDateOverride(result.date);
  }

  Widget _buildPreview(CameraService s) {
    final c = s.controller;
    final size = c?.value.previewSize;
    if (!s.isReady || c == null || size == null) {
      if (s.isRecording) return const ColoredBox(color: Colors.black);
      return Center(
        child: Text(
          s.error ?? 'LOADING...',
          textAlign: TextAlign.center,
          style: OsdText.style(size: 24),
        ),
      );
    }

    Widget preview = ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: size.height,
          height: size.width,
          child: CameraPreview(c),
        ),
      ),
    );

    preview = s.filter.wrapPreview(
      preview,
      sideways: _tilt.quarterTurns.isOdd,
    );
    return SizedBox.expand(child: preview);
  }

  Widget _buildRecordingControls(CameraService s) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _TurnedByDevice(
          turns: _tilt.turns,
          child: _LedButton(
            icon: _LedIcon.photo,
            label: 'PHOTO',
            lit: _photoLit,
            onTap: () => _onSnapWhileRecording(s),
          ),
        ),
        const SizedBox(width: 14),
        _TurnedByDevice(
          turns: _tilt.turns,
          child: _LedButton(
            icon: _LedIcon.stop,
            label: 'STOP',
            size: 76,
            onTap: () => _onShutter(s),
          ),
        ),
        const SizedBox(width: 14),
        _TurnedByDevice(
          turns: _tilt.turns,
          child: _LedButton(
            icon: _LedIcon.flip,
            label: 'FLIP',
            lit: s.isFlipping,
            onTap: () => _onFlip(s),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<CameraService>();
    final recording = s.isRecording;
    final padBottom = MediaQuery.of(context).padding.bottom;
    final barHeight = _barContentHeight + padBottom;
    final padTop = MediaQuery.of(context).padding.top;
    final flashTop = (padTop > 24 ? padTop : 24.0) + 22;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          _buildPreview(s),
          Positioned.fill(
            bottom: recording ? 0 : barHeight,
            child: _OsdHud(
              quarterTurns: _tilt.quarterTurns,
              recording: recording,
              startedAt: s.recordingStartedAt,
              dateOverride: _dateOverride,
              dateBottom: recording ? 102 + padBottom : 30,
              onEditDate: _editDate,
            ),
          ),
          if (!s.isFront && s.isReady)
            Positioned(
              left: 0,
              right: 0,
              top: flashTop,
              child: Center(
                child: _TurnedByDevice(
                  turns: _tilt.turns,
                  child: _FlashButton(
                    level: s.torchLevel,
                    onTap: () => _onFlash(s),
                  ),
                ),
              ),
            ),
          if (s.isReady && s.canZoom)
            Positioned.fill(
              child: _ZoomControls(
                service: s,
                turns: _tilt.turns,
                quarterTurns: _tilt.quarterTurns,
                barBottom: (recording ? 102 + padBottom : barHeight) + 100,
              ),
            ),
          if (recording)
            Positioned(
              left: 0,
              right: 0,
              bottom: 20 + padBottom,
              child: _buildRecordingControls(s),
            )
          else
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: barHeight,
              child: _BottomBar(
                turns: _tilt.turns,
                bottomPad: padBottom,
                mode: s.mode,
                filter: s.filter,
                onMode: () => s.setMode(s.mode == CaptureMode.photo
                    ? CaptureMode.video
                    : CaptureMode.photo),
                onShutter: () => _onShutter(s),
                onFilter: s.nextFilter,
                onFlip: () => _onFlip(s),
              ),
            ),
          if (s.isProcessing)
            Positioned.fill(
              child: AbsorbPointer(
                child: ColoredBox(
                  color: Colors.black,
                  child: Center(
                    child: Text(
                      s.progress == null
                          ? 'PROCESSING...'
                          : 'PROCESSING ${s.progress}%',
                      style: OsdText.style(size: 30),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TurnedByDevice extends StatelessWidget {
  const _TurnedByDevice({required this.turns, required this.child});

  final int turns;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedRotation(
      turns: turns / 4,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      child: child,
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.turns,
    required this.bottomPad,
    required this.mode,
    required this.filter,
    required this.onMode,
    required this.onShutter,
    required this.onFilter,
    required this.onFlip,
  });

  final int turns;
  final double bottomPad;
  final CaptureMode mode;
  final ViewFilter filter;
  final VoidCallback onMode;
  final VoidCallback onShutter;
  final VoidCallback onFilter;
  final VoidCallback onFlip;

  @override
  Widget build(BuildContext context) {
    final isPhoto = mode == CaptureMode.photo;
    final filterOn = filter != ViewFilter.normal;

    return Container(
      color: Colors.black,
      padding: EdgeInsets.fromLTRB(12, 0, 12, bottomPad),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 3,
            child: _TurnedByDevice(
              turns: turns,
              child: _BevelButton(
                label: isPhoto ? 'PHOTO' : 'VIDEO',
                onTap: onMode,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 4,
            child: _TurnedByDevice(
              turns: turns,
              child: _BevelButton(
                label: isPhoto ? 'SHOT' : 'REC',
                height: 64,
                fontSize: 28,
                textColor: isPhoto ? OsdColors.osdBlack : OsdColors.recRed,
                onTap: onShutter,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: _TurnedByDevice(
              turns: turns,
              child: _BevelButton(
                label: 'FILTER',
                subLabel: filter.label,
                subColor: filterOn ? OsdColors.steelBlue : OsdColors.osdBlack,
                onTap: onFilter,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: _TurnedByDevice(
              turns: turns,
              child: _BevelButton(label: 'FLIP', onTap: onFlip),
            ),
          ),
        ],
      ),
    );
  }
}

class _BevelButton extends StatefulWidget {
  const _BevelButton({
    required this.label,
    required this.onTap,
    this.subLabel,
    this.height = 52,
    this.fontSize = 22,
    this.face = OsdColors.plastic,
    this.textColor = OsdColors.osdBlack,
    this.subColor = OsdColors.osdBlack,
  });

  final String label;
  final String? subLabel;
  final VoidCallback onTap;
  final double height;
  final double fontSize;
  final Color face;
  final Color textColor;
  final Color subColor;

  @override
  State<_BevelButton> createState() => _BevelButtonState();
}

class _BevelButtonState extends State<_BevelButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final sub = widget.subLabel;
    final Widget content = sub == null
        ? Text(
            widget.label,
            style: OsdText.button(size: widget.fontSize, color: widget.textColor),
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.label,
                style: OsdText.button(size: 16, color: widget.textColor),
              ),
              Text(
                sub,
                style: OsdText.button(size: 22, color: widget.subColor),
              ),
            ],
          );

    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: Container(
        height: widget.height,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: _down
            ? OsdBevel.pressed(face: widget.face)
            : OsdBevel.raised(face: widget.face),
        child: FittedBox(fit: BoxFit.scaleDown, child: content),
      ),
    );
  }
}

enum _LedIcon { stop, photo, flip }

const List<String> _kStopGrid = [
  '11111',
  '11111',
  '11111',
  '11111',
  '11111',
];

const List<String> _kPhotoGrid = [
  '...111...',
  '111111111',
  '111000111',
  '110111011',
  '110111011',
  '111000111',
  '111111111',
];

const List<String> _kFlipGrid = [
  '......1..',
  '.......1.',
  '111111111',
  '.......1.',
  '......1..',
  '.........',
  '..1......',
  '.1.......',
  '111111111',
  '.1.......',
  '..1......',
];

const Color _kLedOff = Color(0xFF3C3C3C);

const List<String> _kBoltGrid = [
  '...1111',
  '..1111.',
  '.1111..',
  '111111.',
  '..111..',
  '.111...',
  '.11....',
  '.1.....',
];

const List<String> _kPlusGrid = [
  '...11...',
  '...11...',
  '...11...',
  '11111111',
  '11111111',
  '...11...',
  '...11...',
  '...11...',
];

const List<String> _kMinusGrid = [
  '........',
  '........',
  '........',
  '11111111',
  '11111111',
  '........',
  '........',
  '........',
];

/// Botones + y - (se pueden dejar presionados) y la barrita deslizable.
class _ZoomControls extends StatefulWidget {
  const _ZoomControls({
    required this.service,
    required this.turns,
    required this.quarterTurns,
    required this.barBottom,
  });

  final CameraService service;
  final int turns;
  final int quarterTurns;
  final double barBottom;

  @override
  State<_ZoomControls> createState() => _ZoomControlsState();
}

class _ZoomControlsState extends State<_ZoomControls> {
  Timer? _hold;
  Timer? _hide;
  bool _showBar = false;

  @override
  void dispose() {
    _hold?.cancel();
    _hide?.cancel();
    super.dispose();
  }

  void _show() {
    _hide?.cancel();
    if (!_showBar) setState(() => _showBar = true);
  }

  /// La barrita se esconde sola despues de un ratito.
  void _scheduleHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _showBar = false);
    });
  }

  void _step(double factor) =>
      widget.service.setZoom(widget.service.zoom * factor);

  void _press(int direction) {
    _show();
    final factor = direction > 0 ? 1.03 : 1 / 1.03;
    _hold?.cancel();
    _step(direction > 0 ? 1.08 : 1 / 1.08);
    // Si se deja presionado, a los 250 ms empieza a moverse seguido.
    _hold = Timer(const Duration(milliseconds: 250), () {
      _hold = Timer.periodic(
        const Duration(milliseconds: 40),
        (_) => _step(factor),
      );
    });
  }

  void _release() {
    _hold?.cancel();
    _scheduleHide();
  }

  Widget _button(List<String> grid, int direction) {
    return _TurnedByDevice(
      turns: widget.turns,
      child: _ZoomButton(
        grid: grid,
        onDown: () => _press(direction),
        onUp: _release,
      ),
    );
  }

  /// Posicion en la barra (0 a 1) a nivel de zoom, en escala logaritmica.
  void _drag(double x, double width) {
    final s = widget.service;
    final t = (x / width).clamp(0.0, 1.0);
    s.setZoom(s.minZoom * math.pow(s.maxZoom / s.minZoom, t).toDouble());
  }

  Widget _bar() {
    final s = widget.service;
    const width = 260.0;
    final position =
        math.log(s.zoom / s.minZoom) / math.log(s.maxZoom / s.minZoom);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (d) {
        _show();
        _drag(d.localPosition.dx, width);
      },
      onTapUp: (_) => _scheduleHide(),
      onHorizontalDragStart: (_) => _show(),
      onHorizontalDragUpdate: (d) => _drag(d.localPosition.dx, width),
      onHorizontalDragEnd: (_) => _scheduleHide(),
      onHorizontalDragCancel: _scheduleHide,
      child: Container(
        color: const Color(0x99000000),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${s.zoom.toStringAsFixed(1)}x',
              style: OsdText.style(size: 22, color: OsdColors.camcorderYellow),
            ),
            const SizedBox(height: 4),
            CustomPaint(
              size: const Size(width, 28),
              painter: _ZoomRulerPainter(position: position),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final quarter = widget.quarterTurns;
    final bar = RotatedBox(quarterTurns: quarter, child: _bar());
    return Stack(
      children: [
        Positioned(
          right: 28,
          top: 0,
          bottom: 0,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _button(_kPlusGrid, 1),
                const SizedBox(height: 8),
                _TurnedByDevice(
                  turns: widget.turns,
                  child: Text(
                    '${widget.service.zoom.toStringAsFixed(1)}x',
                    style: OsdText.style(size: 24),
                  ),
                ),
                const SizedBox(height: 8),
                _button(_kMinusGrid, -1),
              ],
            ),
          ),
        ),
        // Acostado, la barra se pone en el lado que queda abajo.
        if (_showBar && quarter.isEven)
          Positioned(
            left: 0,
            right: 0,
            bottom: widget.barBottom,
            child: Center(child: bar),
          )
        else if (_showBar)
          Positioned(
            top: 0,
            bottom: 0,
            left: quarter == 1 ? 24 : null,
            right: quarter == 1 ? null : 92,
            child: Center(child: bar),
          ),
      ],
    );
  }
}

class _ZoomRulerPainter extends CustomPainter {
  const _ZoomRulerPainter({required this.position});

  final double position;

  @override
  void paint(Canvas canvas, Size size) {
    final tick = Paint()
      ..color = OsdColors.osdWhite
      ..isAntiAlias = false;
    for (var i = 0; i <= 26; i++) {
      final x = i * size.width / 26;
      final h = i % 5 == 0 ? 18.0 : 10.0;
      canvas.drawRect(Rect.fromLTWH(x - 1, (size.height - h) / 2, 2, h), tick);
    }
    canvas.drawRect(
      Rect.fromLTWH(position * size.width - 2.5, 0, 5, size.height),
      Paint()..color = OsdColors.camcorderYellow,
    );
  }

  @override
  bool shouldRepaint(_ZoomRulerPainter old) => old.position != position;
}

class _ZoomButton extends StatefulWidget {
  const _ZoomButton({
    required this.grid,
    required this.onDown,
    required this.onUp,
  });

  final List<String> grid;
  final VoidCallback onDown;
  final VoidCallback onUp;

  @override
  State<_ZoomButton> createState() => _ZoomButtonState();
}

class _ZoomButtonState extends State<_ZoomButton> {
  bool _down = false;

  void _set(bool down) {
    if (_down == down) return;
    setState(() => _down = down);
    down ? widget.onDown() : widget.onUp();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: Container(
        width: 52,
        height: 52,
        padding: const EdgeInsets.all(4),
        decoration: _down ? OsdBevel.pressed() : OsdBevel.raised(),
        child: Container(
          alignment: Alignment.center,
          decoration: OsdBevel.inset(face: const Color(0xFF111111)),
          child: CustomPaint(
            size: const Size(20, 20),
            painter: _PixelIconPainter(
              grid: widget.grid,
              color: OsdColors.camcorderYellow,
            ),
          ),
        ),
      ),
    );
  }
}

class _FlashButton extends StatefulWidget {
  const _FlashButton({required this.level, required this.onTap});

  final int level;
  final VoidCallback onTap;

  @override
  State<_FlashButton> createState() => _FlashButtonState();
}

class _FlashButtonState extends State<_FlashButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final on = widget.level > 0;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: Container(
        width: 52,
        height: 56,
        padding: const EdgeInsets.all(4),
        decoration: _down ? OsdBevel.pressed() : OsdBevel.raised(),
        child: Container(
          decoration: OsdBevel.inset(face: const Color(0xFF111111)),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CustomPaint(
                size: const Size(22, 22),
                painter: _PixelIconPainter(
                  grid: _kBoltGrid,
                  color: on ? OsdColors.camcorderYellow : _kLedOff,
                ),
              ),
              if (CameraService.torchMaxLevel > 1) ...[
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 1; i <= CameraService.torchMaxLevel; i++)
                      Container(
                        width: 8,
                        height: 5,
                        margin: const EdgeInsets.symmetric(horizontal: 1),
                        color: widget.level >= i
                            ? OsdColors.camcorderYellow
                            : _kLedOff,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _LedButton extends StatefulWidget {
  const _LedButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.lit = false,
    this.size = 68,
  });

  final _LedIcon icon;
  final String label;
  final VoidCallback onTap;
  final bool lit;
  final double size;

  @override
  State<_LedButton> createState() => _LedButtonState();
}

class _LedButtonState extends State<_LedButton> {
  bool _down = false;

  List<String> get _grid {
    switch (widget.icon) {
      case _LedIcon.stop:
        return _kStopGrid;
      case _LedIcon.photo:
        return _kPhotoGrid;
      case _LedIcon.flip:
        return _kFlipGrid;
    }
  }

  Color get _litColor {
    switch (widget.icon) {
      case _LedIcon.stop:
        return OsdColors.recRed;
      case _LedIcon.photo:
        return OsdColors.lime;
      case _LedIcon.flip:
        return OsdColors.bubblegum;
    }
  }

  @override
  Widget build(BuildContext context) {
    final lit = widget.lit || _down;

    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: Container(
        width: widget.size,
        height: widget.size,
        padding: const EdgeInsets.all(6),
        decoration: _down ? OsdBevel.pressed() : OsdBevel.raised(),
        child: Column(
          children: [
            Expanded(
              child: Container(
                width: double.infinity,
                alignment: Alignment.center,
                decoration: OsdBevel.inset(face: const Color(0xFF111111)),
                child: CustomPaint(
                  size: const Size(24, 24),
                  painter: _PixelIconPainter(
                    grid: _grid,
                    color: lit ? _litColor : _kLedOff,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 3),
            Text(widget.label, style: OsdText.button(size: 16)),
          ],
        ),
      ),
    );
  }
}

class _PixelIconPainter extends CustomPainter {
  const _PixelIconPainter({required this.grid, required this.color});

  final List<String> grid;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rows = grid.length;
    final cols = grid.first.length;
    final cell = size.shortestSide / (rows > cols ? rows : cols);
    final ox = (size.width - cols * cell) / 2;
    final oy = (size.height - rows * cell) / 2;
    final paint = Paint()
      ..color = color
      ..isAntiAlias = false;

    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        if (grid[r][c] == '1') {
          canvas.drawRect(
            Rect.fromLTWH(ox + c * cell, oy + r * cell, cell + 0.6, cell + 0.6),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_PixelIconPainter old) =>
      old.color != color || old.grid != grid;
}

class _OsdHud extends StatefulWidget {
  const _OsdHud({
    required this.quarterTurns,
    required this.recording,
    required this.startedAt,
    required this.dateOverride,
    required this.dateBottom,
    required this.onEditDate,
  });

  final int quarterTurns;
  final bool recording;
  final DateTime? startedAt;
  final DateTime? dateOverride;
  final double dateBottom;
  final VoidCallback onEditDate;

  @override
  State<_OsdHud> createState() => _OsdHudState();
}

class _OsdHudState extends State<_OsdHud> {
  final Battery _battery = Battery();
  Timer? _ticker;
  Timer? _batteryTimer;
  int _tick = 0;
  int _batteryLevel = 100;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted) setState(() => _tick++);
    });
    _readBattery();
    _batteryTimer =
        Timer.periodic(const Duration(seconds: 30), (_) => _readBattery());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _batteryTimer?.cancel();
    super.dispose();
  }

  Future<void> _readBattery() async {
    try {
      final level = await _battery.batteryLevel;
      if (mounted) setState(() => _batteryLevel = level);
    } catch (_) {
    }
  }

  String _fmt(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final blinkOn = (_tick ~/ 2) % 2 == 0;
    final startedAt = widget.startedAt;
    final elapsed = startedAt == null ? Duration.zero : now.difference(startedAt);
    final date = widget.dateOverride ?? now;
    final timeText = DateFormat('hh:mm a', 'en_US').format(now);
    final dateText =
        DateFormat('MMM dd yyyy', 'en_US').format(date).toUpperCase();

    final padTop = MediaQuery.of(context).padding.top;
    final frameTop = (padTop > 24 ? padTop : 24.0) + 10;
    final textTop = frameTop + 14;

    final blocks = _batteryLevel <= 0
        ? 0
        : (_batteryLevel / 25).ceil().clamp(1, 4).toInt();
    final lowBattery = blocks <= 1;

    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: HudFramePainter(
                inset: EdgeInsets.fromLTRB(18, frameTop, 18, 18),
              ),
            ),
          ),
        ),

        Positioned(
          left: 32,
          top: textTop,
          child: RotatedBox(
            quarterTurns: widget.quarterTurns,
            child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.recording)
                Opacity(
                  opacity: blinkOn ? 1 : 0,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 14,
                        height: 14,
                        decoration: const BoxDecoration(
                          color: OsdColors.recRed,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black,
                              offset: Offset(1.5, 1.5),
                              blurRadius: 0,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'REC',
                        style: OsdText.style(size: 30, color: OsdColors.recRed),
                      ),
                    ],
                  ),
                )
              else
                Text('STBY', style: OsdText.style(size: 30)),
              const SizedBox(height: 4),
              Text(_fmt(elapsed), style: OsdText.style(size: 28)),
            ],
            ),
          ),
        ),

        Positioned(
          right: 32,
          top: textTop,
          child: RotatedBox(
            quarterTurns: widget.quarterTurns,
            child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              CustomPaint(
                size: const Size(35, 17),
                painter: HudBatteryPainter(
                  blocks: blocks,
                  color: lowBattery && blinkOn
                      ? OsdColors.recRed
                      : OsdColors.osdWhite,
                ),
              ),
              const SizedBox(height: 6),
              Text('SP', style: OsdText.style(size: 28)),
            ],
            ),
          ),
        ),

        Positioned(
          right: 32,
          bottom: widget.dateBottom,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.recording ? null : widget.onEditDate,
            child: RotatedBox(
              quarterTurns: widget.quarterTurns,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(timeText, style: OsdText.style(size: 30)),
                  const SizedBox(height: 2),
                  Text(dateText, style: OsdText.style(size: 30)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DateResult {
  const _DateResult(this.date);

  final DateTime? date;
}

class _DateDialog extends StatefulWidget {
  const _DateDialog({required this.initial});

  final DateTime initial;

  @override
  State<_DateDialog> createState() => _DateDialogState();
}

class _DateDialogState extends State<_DateDialog> {
  late int _year = widget.initial.year.clamp(1980, 2099).toInt();
  late int _month = widget.initial.month;
  late int _day = widget.initial.day;

  void _change({int dy = 0, int dm = 0, int dd = 0}) {
    setState(() {
      _year = (_year + dy).clamp(1980, 2099).toInt();
      _month = (_month - 1 + dm) % 12 + 1;
      final maxDay = DateTime(_year, _month + 1, 0).day;
      _day = _day.clamp(1, maxDay).toInt();
      _day = (_day - 1 + dd) % maxDay + 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final monthName =
        DateFormat('MMM', 'en_US').format(DateTime(2000, _month)).toUpperCase();

    return Dialog(
      backgroundColor: OsdColors.plastic,
      elevation: 0,
      shape: const RoundedRectangleBorder(),
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: Container(
        decoration: OsdBevel.raised(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: OsdColors.steelBlue,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Text('SET DATE', style: OsdText.style(size: 24)),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _StepRow(
                    label: 'MONTH',
                    value: monthName,
                    onMinus: () => _change(dm: -1),
                    onPlus: () => _change(dm: 1),
                  ),
                  const SizedBox(height: 10),
                  _StepRow(
                    label: 'DAY',
                    value: _day.toString().padLeft(2, '0'),
                    onMinus: () => _change(dd: -1),
                    onPlus: () => _change(dd: 1),
                  ),
                  const SizedBox(height: 10),
                  _StepRow(
                    label: 'YEAR',
                    value: '$_year',
                    onMinus: () => _change(dy: -1),
                    onPlus: () => _change(dy: 1),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Row(
                children: [
                  Expanded(
                    child: _BevelButton(
                      label: 'TODAY',
                      height: 44,
                      onTap: () =>
                          Navigator.of(context).pop(const _DateResult(null)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _BevelButton(
                      label: 'CANCEL',
                      height: 44,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _BevelButton(
                      label: 'OK',
                      height: 44,
                      face: OsdColors.lime,
                      onTap: () => Navigator.of(context)
                          .pop(_DateResult(DateTime(_year, _month, _day))),
                    ),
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

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.label,
    required this.value,
    required this.onMinus,
    required this.onPlus,
  });

  final String label;
  final String value;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 72,
          child: Text(label, style: OsdText.button(size: 22)),
        ),
        SizedBox(
          width: 44,
          child: _BevelButton(label: '<', height: 40, onTap: onMinus),
        ),
        Expanded(
          child: Container(
            height: 40,
            alignment: Alignment.center,
            margin: const EdgeInsets.symmetric(horizontal: 8),
            decoration: OsdBevel.inset(),
            child: Text(value, style: OsdText.style(size: 24)),
          ),
        ),
        SizedBox(
          width: 44,
          child: _BevelButton(label: '>', height: 40, onTap: onPlus),
        ),
      ],
    );
  }
}