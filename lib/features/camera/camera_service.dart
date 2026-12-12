import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';

enum CaptureMode { photo, video }

/// Maneja el CameraController: init, cambio de camara, foto y video.
/// Siempre usa ResolutionPreset.max para conservar la nitidez nativa.
///
/// Mientras se graba:
/// - [takePhoto] saca una foto sin detener el video.
/// - [switchCamera] cierra el clip actual (lo guarda en galeria), cambia de
///   camara y arranca un clip nuevo. La "sesion" de grabacion sigue activa
///   y el cronometro no se reinicia.
class CameraService extends ChangeNotifier {
  List<CameraDescription> _cameras = [];
  CameraController? _controller;
  int _cameraIndex = 0;
  CaptureMode _mode = CaptureMode.photo;

  /// Sesion de grabacion. Sigue en true durante un flip para que la UI no
  /// parpadee.
  bool _isRecording = false;
  bool _busy = false;
  bool _flipping = false;
  DateTime? _recordingStartedAt;
  int _clipsSaved = 0;
  String? _error;

  CameraController? get controller => _controller;
  CaptureMode get mode => _mode;
  bool get isRecording => _isRecording;
  bool get isFlipping => _flipping;
  bool get isReady => _controller?.value.isInitialized ?? false;
  String? get error => _error;

  /// Momento en que arranco la sesion de grabacion (null si no graba).
  DateTime? get recordingStartedAt => _recordingStartedAt;

  /// Clips guardados en la sesion actual / la ultima sesion.
  int get clipsSaved => _clipsSaved;

  bool get isFront =>
      _cameras.isNotEmpty &&
      _cameras[_cameraIndex].lensDirection == CameraLensDirection.front;

  /// Busca las camaras y arranca con la trasera.
  Future<void> init() async {
    try {
      _cameras = await availableCameras();
    } on CameraException catch (e) {
      _error = 'CAMERA ERR: ${e.code}';
      notifyListeners();
      return;
    }
    if (_cameras.isEmpty) {
      _error = 'NO CAMERA FOUND';
      notifyListeners();
      return;
    }
    final back = _cameras
        .indexWhere((c) => c.lensDirection == CameraLensDirection.back);
    _cameraIndex = back >= 0 ? back : 0;
    await _startController(_cameras[_cameraIndex]);
  }

  Future<void> _startController(CameraDescription description) async {
    final old = _controller;
    _controller = null;
    notifyListeners();
    await old?.dispose();

    final controller = CameraController(
      description,
      ResolutionPreset.max,
      enableAudio: true,
      imageFormatGroup: defaultTargetPlatform == TargetPlatform.android
          ? ImageFormatGroup.yuv420
          : ImageFormatGroup.bgra8888,
    );

    try {
      await controller.initialize();
      _controller = controller;
      _error = null;
    } on CameraException catch (e) {
      await controller.dispose();
      _error = 'CAMERA ERR: ${e.code}';
    }
    notifyListeners();
  }

  void _advanceCameraIndex() {
    final currentDir = _cameras[_cameraIndex].lensDirection;
    final next = _cameras.indexWhere((c) => c.lensDirection != currentDir);
    _cameraIndex = next >= 0 ? next : (_cameraIndex + 1) % _cameras.length;
  }

  void _endRecordingSession() {
    _isRecording = false;
    _recordingStartedAt = null;
  }

  /// Cambia entre trasera y frontal. Si esta grabando, parte el video en
  /// dos clips (el primero se guarda solo en galeria).
  Future<void> switchCamera() async {
    if (_busy || _cameras.length < 2) return;
    _busy = true;
    try {
      if (_isRecording) {
        await _flipWhileRecording();
      } else {
        _advanceCameraIndex();
        await _startController(_cameras[_cameraIndex]);
      }
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> _flipWhileRecording() async {
    final current = _controller;
    if (current == null ||
        !current.value.isInitialized ||
        !current.value.isRecordingVideo) {
      _endRecordingSession();
      return;
    }

    _flipping = true;
    notifyListeners();
    try {
      // 1) Cerrar y guardar el clip actual.
      try {
        final file = await current.stopVideoRecording();
        await Gal.putVideo(file.path);
        _clipsSaved++;
      } on CameraException catch (e) {
        _error = 'VIDEO ERR: ${e.code}';
        _endRecordingSession();
        return;
      } on GalException catch (e) {
        _error = 'SAVE ERR: ${e.type.name}';
        _endRecordingSession();
        return;
      }

      // 2) Cambiar de camara.
      _advanceCameraIndex();
      await _startController(_cameras[_cameraIndex]);
      final next = _controller;
      if (next == null || !next.value.isInitialized) {
        _endRecordingSession();
        return;
      }

      // 3) Arrancar el clip nuevo.
      try {
        await next.startVideoRecording();
        _error = null;
      } on CameraException catch (e) {
        _error = 'VIDEO ERR: ${e.code}';
        _endRecordingSession();
      }
    } finally {
      _flipping = false;
    }
  }

  void setMode(CaptureMode mode) {
    if (_isRecording || _mode == mode) return;
    _mode = mode;
    notifyListeners();
  }

  /// Toma una foto y la guarda en la galeria. Tambien funciona mientras se
  /// graba video. Devuelve la ruta o null.
  Future<String?> takePhoto() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized || _busy) {
      return null;
    }
    if (c.value.isTakingPicture) return null;
    _busy = true;
    try {
      final file = await c.takePicture();
      await Gal.putImage(file.path);
      _error = null;
      return file.path;
    } on CameraException catch (e) {
      _error = 'PHOTO ERR: ${e.code}';
      return null;
    } on GalException catch (e) {
      _error = 'SAVE ERR: ${e.type.name}';
      return null;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// Inicia o detiene la grabacion. Al detener, guarda en galeria y
  /// devuelve la ruta (null al iniciar o si falla).
  Future<String?> toggleRecording() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized || _busy) return null;
    _busy = true;
    try {
      if (!_isRecording) {
        await c.startVideoRecording();
        _isRecording = true;
        _recordingStartedAt = DateTime.now();
        _clipsSaved = 0;
        _error = null;
        return null;
      } else {
        final file = await c.stopVideoRecording();
        _isRecording = false;
        _recordingStartedAt = null;
        await Gal.putVideo(file.path);
        _clipsSaved++;
        return file.path;
      }
    } on CameraException catch (e) {
      _isRecording = c.value.isRecordingVideo;
      if (!_isRecording) _recordingStartedAt = null;
      _error = 'VIDEO ERR: ${e.code}';
      return null;
    } on GalException catch (e) {
      _error = 'SAVE ERR: ${e.type.name}';
      return null;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// Libera la camara cuando la app pasa a segundo plano.
  Future<void> pause() async {
    if (_isRecording) {
      try {
        final file = await _controller?.stopVideoRecording();
        if (file != null) {
          await Gal.putVideo(file.path);
          _clipsSaved++;
        }
      } catch (_) {}
      _endRecordingSession();
    }
    final old = _controller;
    _controller = null;
    notifyListeners();
    await old?.dispose();
  }

  /// Reabre la camara al volver a primer plano.
  Future<void> resume() async {
    if (_controller != null || _cameras.isEmpty) return;
    await _startController(_cameras[_cameraIndex]);
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }
}