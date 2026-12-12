import 'package:battery_plus/battery_plus.dart';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:kokimera_v1/features/camera/hud_renderer.dart';
import 'package:kokimera_v1/features/camera/video_merger.dart';
import 'package:kokimera_v1/features/camera/view_filter.dart';

enum CaptureMode { photo, video }

class CameraService extends ChangeNotifier {
  static const MethodChannel _torchChannel = MethodChannel('kokimera/torch');
  static int get torchMaxLevel =>
      defaultTargetPlatform == TargetPlatform.iOS ? 3 : 1;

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
  double _zoom = 1;
  double _minZoom = 1;
  double _maxZoom = 1;
  int _torchLevel = 0;
  bool _torchGraded = false;
  bool _pluginTorchOn = false;
  bool _processing = false;
  int? _progress;
  bool _appPaused = false;
  String? _sessionChain;
  int _sessionQuarter = 0;
  String? _sessionAudio;

  /// Lo actualiza la pantalla con el acelerometro.
  int quarter = 0;
  HudSource? _sessionHud;
  DateTime? _dateOverride;
  final Battery _battery = Battery();
  final List<String> _pendingClips = [];

  CameraController? get controller => _controller;
  CaptureMode get mode => _mode;
  bool get isRecording => _isRecording;
  bool get isFlipping => _flipping;
  bool get isProcessing => _processing;

  /// Porcentaje del guardado de video (null en fotos).
  int? get progress => _progress;
  bool get isReady => _controller?.value.isInitialized ?? false;
  String? get error => _error;

  ViewFilter get filter => _filter;

  double get exposureOffset => _exposureOffset;

  int get torchLevel => _torchLevel;

  double get zoom => _zoom;

  bool get canZoom => _maxZoom > _minZoom;

  bool get torchGraded => _torchGraded;

  DateTime? get recordingStartedAt => _recordingStartedAt;

  int get clipsSaved => _clipsSaved;

  bool get isFront =>
      _cameras.isNotEmpty &&
      _cameras[_cameraIndex].lensDirection == CameraLensDirection.front;

  void setDateOverride(DateTime? date) {
    _dateOverride = date;
  }

  Future<int> _readBattery() async {
    try {
      return await _battery.batteryLevel;
    } catch (_) {
      return 100;
    }
  }

  Future<HudSnapshot> _snapshotAt(DateTime at) async {
    final started = _recordingStartedAt;
    final elapsed =
        (_isRecording && started != null) ? at.difference(started) : Duration.zero;
    return HudSnapshot(
      recording: _isRecording,
      blinkOn: true,
      elapsed: elapsed,
      clock: at,
      date: _dateOverride ?? at,
      batteryLevel: await _readBattery(),
    );
  }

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
      _pluginTorchOn = false;
      await _applyExposure();
      await _applyTorch();
      await _setupZoom();
    } on CameraException catch (e) {
      await controller.dispose();
      _error = 'CAMERA ERR: ${e.code}';
    }
    notifyListeners();
  }

  Future<void> _setupZoom() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    try {
      _minZoom = await c.getMinZoomLevel();
      _maxZoom = (await c.getMaxZoomLevel()).clamp(_minZoom, 8.0);
      _zoom = _zoom.clamp(_minZoom, _maxZoom);
      await c.setZoomLevel(_zoom);
    } on CameraException {
      _zoom = _minZoom = _maxZoom = 1;
    }
  }

  /// [direction] es 1 para acercar y -1 para alejar, en pasos de 0.5x.
  Future<void> stepZoom(int direction) async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    final next = (((_zoom * 2).round() + direction) / 2)
        .clamp(_minZoom, _maxZoom);
    if (next == _zoom) return;
    _zoom = next;
    notifyListeners();
    try {
      await c.setZoomLevel(next);
    } on CameraException {
      _error = 'ZOOM ERR';
    }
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
    if (defaultTargetPlatform != TargetPlatform.iOS) return false;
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

    try {
      if (level == 0) {
        await _nativeTorch(0);
        await c.setFlashMode(FlashMode.off);
        _pluginTorchOn = false;
        _torchGraded = false;
        return;
      }

      final native = await _nativeTorch(level);
      if (native) {
        if (_pluginTorchOn) {
          await c.setFlashMode(FlashMode.off);
          _pluginTorchOn = false;
          await _nativeTorch(level);
        }
        _torchGraded = true;
      } else {
        await c.setFlashMode(FlashMode.torch);
        _pluginTorchOn = true;
        _torchGraded = false;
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
    _zoom = 1;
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

  /// Apaga flash y camara para no gastar bateria mientras se procesa.
  Future<void> _shutDownCamera() async {
    final old = _controller;
    _torchLevel = 0;
    _torchGraded = false;
    _pluginTorchOn = false;
    await _nativeTorch(0);
    try {
      await old?.setFlashMode(FlashMode.off);
    } on CameraException {
      // Al cerrar la camara el flash se apaga de todos modos.
    }
    _controller = null;
    notifyListeners();
    await old?.dispose();
  }

  void _onProgress(double value) {
    final percent = (value * 100).floor().clamp(0, 99);
    if (percent == _progress) return;
    _progress = percent;
    notifyListeners();
  }

  Future<String?> _finalizeSession() async {
    final clips = List<String>.from(_pendingClips);
    _pendingClips.clear();
    _clipsSaved = 0;
    if (clips.isEmpty) return null;

    final chain = _sessionChain;
    final hud = _sessionHud;

    String? savedPath;
    try {
      _processing = true;
      _progress = 0;
      notifyListeners();
      await _shutDownCamera();
      final merged =
          await VideoMerger.merge(
        clips,
        colorChain: chain,
        audioGraph: _sessionAudio,
        hud: hud,
        quarter: _sessionQuarter,
        onProgress: _onProgress,
      );
      if (merged != null) {
        await Gal.putVideo(merged);
        _clipsSaved = 1;
        savedPath = merged;
        if (merged != clips.first) {
          await VideoMerger.cleanup([...clips, merged]);
        }
      } else {
        for (final path in clips) {
          await Gal.putVideo(path);
          _clipsSaved++;
          savedPath = path;
        }
      }
      _error = null;
    } on GalException catch (e) {
      _error = 'SAVE ERR: ${e.type.name}';
      savedPath = null;
    } finally {
      _sessionHud = null;
      _processing = false;
      _progress = null;
      notifyListeners();
      if (!_appPaused && _cameras.isNotEmpty) {
        await _startController(_cameras[_cameraIndex]);
      }
    }
    return savedPath;
  }

  Future<void> _flipWhileRecording() async {
    final current = _controller;
    if (current == null ||
        !current.value.isInitialized ||
        !current.value.isRecordingVideo) {
      _endRecordingSession();
      await _finalizeSession();
      return;
    }

    _flipping = true;
    notifyListeners();
    try {
      try {
        final file = await current.stopVideoRecording();
        _pendingClips.add(file.path);
      } on CameraException catch (e) {
        _error = 'VIDEO ERR: ${e.code}';
        _endRecordingSession();
        await _finalizeSession();
        return;
      }

      _advanceCameraIndex();
      await _startController(_cameras[_cameraIndex]);
      final next = _controller;
      if (next == null || !next.value.isInitialized) {
        _endRecordingSession();
        await _finalizeSession();
        return;
      }

      try {
        await next.startVideoRecording();
        _error = null;
      } on CameraException catch (e) {
        _error = 'VIDEO ERR: ${e.code}';
        _endRecordingSession();
        await _finalizeSession();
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
      final shotQuarter = quarter;
      final file = await c.takePicture();
      final capturedAt = DateTime.now();
      var path = file.path;
      final chain = _filter.ffmpegChain;
      final hud = await _snapshotAt(capturedAt);
      if (!_isRecording) {
        _processing = true;
        notifyListeners();
      }
      final filtered = await VideoMerger.filterImage(
        path,
        chain,
        hud: hud,
        quarter: shotQuarter,
      );
      if (filtered != null) {
        await VideoMerger.cleanup([path]);
        path = filtered;
      }
      await Gal.putImage(path);
      if (path != file.path) await VideoMerger.cleanup([path]);
      _error = null;
      return path;
    } on CameraException catch (e) {
      _error = 'PHOTO ERR: ${e.code}';
      return null;
    } on GalException catch (e) {
      _error = 'SAVE ERR: ${e.type.name}';
      return null;
    } finally {
      _processing = false;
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
        final battery = await _readBattery();
        await c.startVideoRecording();
        _isRecording = true;
        final startedAt = DateTime.now();
        _recordingStartedAt = startedAt;
        _sessionChain = _filter.videoChain;
        _sessionQuarter = quarter;
        _sessionAudio = _filter.audioGraph;
        _sessionHud = HudSource(
          startedAt: startedAt,
          batteryLevel: battery,
          dateOverride: _dateOverride,
        );
        _pendingClips.clear();
        _clipsSaved = 0;
        _error = null;
        return null;
      } else {
        final file = await c.stopVideoRecording();
        _isRecording = false;
        _recordingStartedAt = null;
        _pendingClips.add(file.path);
        notifyListeners();
        return await _finalizeSession();
      }
    } on CameraException catch (e) {
      _isRecording = c.value.isRecordingVideo;
      if (!_isRecording) _recordingStartedAt = null;
      _error = 'VIDEO ERR: ${e.code}';
      if (!_isRecording && _pendingClips.isNotEmpty) {
        await _finalizeSession();
      }
      return null;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> pause() async {
    _appPaused = true;
    if (_isRecording) {
      try {
        final file = await _controller?.stopVideoRecording();
        if (file != null) _pendingClips.add(file.path);
      } catch (_) {
        _error = 'VIDEO ERR';
      }
      _endRecordingSession();
      await _finalizeSession();
    }
    await _nativeTorch(0);
    final old = _controller;
    _controller = null;
    notifyListeners();
    await old?.dispose();
  }

  Future<void> resume() async {
    _appPaused = false;
    if (_processing || _controller != null || _cameras.isEmpty) return;
    await _startController(_cameras[_cameraIndex]);
  }

  @override
  void dispose() {
    _nativeTorch(0);
    _controller?.dispose();
    super.dispose();
  }
}