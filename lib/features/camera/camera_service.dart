import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';

enum CaptureMode { photo, video }

/// Maneja el CameraController: init, cambio de camara, foto y video.
/// Siempre usa ResolutionPreset.max para conservar la nitidez nativa.
class CameraService extends ChangeNotifier {
  List<CameraDescription> _cameras = [];
  CameraController? _controller;
  int _cameraIndex = 0;
  CaptureMode _mode = CaptureMode.photo;
  bool _isRecording = false;
  bool _busy = false;
  String? _error;

  CameraController? get controller => _controller;
  CaptureMode get mode => _mode;
  bool get isRecording => _isRecording;
  bool get isReady => _controller?.value.isInitialized ?? false;
  String? get error => _error;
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

  /// Cambia entre trasera y frontal. Ignorado si esta grabando.
  Future<void> switchCamera() async {
    if (_busy || _isRecording || _cameras.length < 2) return;
    _busy = true;
    final currentDir = _cameras[_cameraIndex].lensDirection;
    final next = _cameras.indexWhere((c) => c.lensDirection != currentDir);
    _cameraIndex = next >= 0 ? next : (_cameraIndex + 1) % _cameras.length;
    await _startController(_cameras[_cameraIndex]);
    _busy = false;
  }

  void setMode(CaptureMode mode) {
    if (_isRecording || _mode == mode) return;
    _mode = mode;
    notifyListeners();
  }

  /// Toma una foto y la guarda en la galeria. Devuelve la ruta o null.
  Future<String?> takePhoto() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized || _busy || _isRecording) {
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
        _error = null;
        return null;
      } else {
        final file = await c.stopVideoRecording();
        _isRecording = false;
        await Gal.putVideo(file.path);
        return file.path;
      }
    } on CameraException catch (e) {
      _isRecording = c.value.isRecordingVideo;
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
        if (file != null) await Gal.putVideo(file.path);
      } catch (_) {}
      _isRecording = false;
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