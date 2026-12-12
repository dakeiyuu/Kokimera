import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:kokimera_v1/features/camera/view_filter.dart';

enum CaptureMode { photo, video }

class CameraService extends ChangeNotifier {
  static const MethodChannel _torchChannel = MethodChannel('kokimera/torch');
  static const int torchMaxLevel = 3;

  List<CameraDescription> _cameras = [];
  CameraController? _controller;
  int _cameraIndex = 0;
  CaptureMode _mode = CaptureMode.photo;

  bool _isRecording = false;
  bool _busy = false;
  bool _flipping = false;
  DateTime? _recordingStartedAt;
  int _clipsSaved = 0;
  String? _error;
  ViewFilter _filter = ViewFilter.normal;
  double _exposureOffset = 0;
  int _torchLevel = 0;
  bool _torchGraded = false;

  CameraController? get controller => _controller;
  CaptureMode get mode => _mode;
  bool get isRecording => _isRecording;
  bool get isFlipping => _flipping;
  bool get isReady => _controller?.value.isInitialized ?? false;
  String? get error => _error;

  ViewFilter get filter => _filter;

  double get exposureOffset => _exposureOffset;

  int get torchLevel => _torchLevel;

  bool get torchGraded => _torchGraded;

  DateTime? get recordingStartedAt => _recordingStartedAt;

  int get clipsSaved => _clipsSaved;

  bool get isFront =>
      _cameras.isNotEmpty &&
      _cameras[_cameraIndex].lensDirection == CameraLensDirection.front;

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
      await _applyExposure();
      await _applyTorch();
    } on CameraException catch (e) {
      await controller.dispose();
      _error = 'CAMERA ERR: ${e.code}';
    }
    notifyListeners();
  }

  Future<void> _applyExposure() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    try {
      if (_filter.boostsExposure) {
        final max = await c.getMaxExposureOffset();
        await c.setExposureOffset(max);
        _exposureOffset = max;
      } else {
        await c.setExposureOffset(0);
        _exposureOffset = 0;
      }
    } on CameraException {
      _exposureOffset = 0;
    }
  }

  Future<void> setFilter(ViewFilter filter) async {
    if (_filter == filter) return;
    _filter = filter;
    notifyListeners();
    await _applyExposure();
    notifyListeners();
  }

  Future<void> nextFilter() => setFilter(_filter.next);

  Future<bool> _nativeTorch(int level) async {
    try {
      final ok = await _torchChannel
          .invokeMethod<bool>('setLevel', <String, int>{'level': level});
      return ok ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> _applyTorch() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    if (isFront) _torchLevel = 0;
    final level = _torchLevel;
    final native = await _nativeTorch(level);
    _torchGraded = native && level > 0;
    try {
      if (level > 0 && !native) {
        await c.setFlashMode(FlashMode.torch);
      } else {
        await c.setFlashMode(FlashMode.off);
      }
    } on CameraException {
      _torchGraded = false;
    }
  }

  Future<void> cycleTorch() async {
    if (_controller == null || isFront) return;
    _torchLevel = (_torchLevel + 1) % (torchMaxLevel + 1);
    notifyListeners();
    await _applyTorch();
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

      _advanceCameraIndex();
      await _startController(_cameras[_cameraIndex]);
      final next = _controller;
      if (next == null || !next.value.isInitialized) {
        _endRecordingSession();
        return;
      }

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
    await _nativeTorch(0);
    final old = _controller;
    _controller = null;
    notifyListeners();
    await old?.dispose();
  }

  Future<void> resume() async {
    if (_controller != null || _cameras.isEmpty) return;
    await _startController(_cameras[_cameraIndex]);
  }

  @override
  void dispose() {
    _nativeTorch(0);
    _controller?.dispose();
    super.dispose();
  }
}