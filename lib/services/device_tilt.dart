import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// Detecta como estas sosteniendo el celular (aunque la pantalla este fija en
/// portrait) usando el acelerometro.
///
/// - [quarterTurns]: 0 = normal, 1 = celular girado a la izquierda
///   (landscape), 2 = boca abajo, 3 = girado a la derecha. Es el numero de
///   cuartos de vuelta en sentido horario que hay que aplicar a la interfaz
///   para que se vea derecha.
/// - [turns]: igual, pero acumulado y sin envolver, para animar siempre por
///   el camino corto (de 3 a 0 gira +90, no -270).
class DeviceTilt extends ChangeNotifier {
  StreamSubscription<AccelerometerEvent>? _sub;

  // Gravedad filtrada (m/s^2) en los ejes del celular.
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
    const alpha = 0.25; // filtro pasa-bajos
    _ax += (e.x - _ax) * alpha;
    _ay += (e.y - _ay) * alpha;
    _az += (e.z - _az) * alpha;

    // Casi plano sobre la mesa: no se sabe cual es "arriba", se queda igual.
    if (_az.abs() > 8.0) return;

    final next = _candidate();
    if (next != _quarter) _apply(next);
  }

  int _candidate() {
    final ax = _ax.abs();
    final ay = _ay.abs();
    final currentIsPortrait = _quarter == 0 || _quarter == 2;

    // Para cambiar de eje hay que ganarle al eje actual por un margen.
    // Evita que parpadee cuando el celular esta a ~45 grados.
    final bool portrait =
        currentIsPortrait ? !(ax > ay * 1.3) : ay > ax * 1.3;

    if (portrait) return _ay >= 0 ? 0 : 2;
    return _ax >= 0 ? 1 : 3;
  }

  void _apply(int q) {
    var delta = (q - _quarter) % 4; // 0..3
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