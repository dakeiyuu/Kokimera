import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';

class DeviceTilt extends ChangeNotifier {
  StreamSubscription<AccelerometerEvent>? _sub;

  double _ax = 0;
  double _ay = 9.8;
  double _az = 0;

  int _quarter = 0;
  int _turns = 0;

  int get quarterTurns => _quarter;
  int get turns => _turns;

  void start() {
    _sub ??= accelerometerEventStream(
      samplingPeriod: SensorInterval.uiInterval,
    ).listen(_onEvent, onError: (Object _) {});
  }

  void _onEvent(AccelerometerEvent e) {
    const alpha = 0.25;
    _ax += (e.x - _ax) * alpha;
    _ay += (e.y - _ay) * alpha;
    _az += (e.z - _az) * alpha;

    if (_az.abs() > 8.0) return;

    final next = _candidate();
    if (next != _quarter) _apply(next);
  }

  int _candidate() {
    final ax = _ax.abs();
    final ay = _ay.abs();
    final currentIsPortrait = _quarter == 0 || _quarter == 2;

    final bool portrait =
        currentIsPortrait ? !(ax > ay * 1.3) : ay > ax * 1.3;

    if (portrait) return _ay >= 0 ? 0 : 2;
    return _ax >= 0 ? 1 : 3;
  }

  void _apply(int q) {
    var delta = (q - _quarter) % 4;
    if (delta == 3) delta = -1;
    _turns += delta;
    _quarter = q;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _sub = null;
    super.dispose();
  }
}