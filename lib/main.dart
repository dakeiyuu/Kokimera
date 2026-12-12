import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:kokimera_v1/core/theme/osd_theme.dart';
import 'package:kokimera_v1/features/camera/camera_service.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const KokimeraApp());
}

class KokimeraApp extends StatelessWidget {
  const KokimeraApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kokimera',
      debugShowCheckedModeBanner: false,
      theme: OsdTheme.theme,
      home: const PermissionGate(),
    );
  }
}

/// Pide camara + microfono + acceso a galeria antes de abrir el visor.
class PermissionGate extends StatefulWidget {
  const PermissionGate({super.key});

  @override
  State<PermissionGate> createState() => _PermissionGateState();
}

class _PermissionGateState extends State<PermissionGate> {
  bool? _granted;

  @override
  void initState() {
    super.initState();
    _request();
  }

  Future<void> _request() async {
    final statuses =
        await [Permission.camera, Permission.microphone].request();
    var ok = statuses.values.every((s) => s.isGranted);
    if (ok) {
      try {
        ok = await Gal.requestAccess();
      } catch (_) {
        ok = false;
      }
    }
    if (mounted) setState(() => _granted = ok);
  }

  @override
  Widget build(BuildContext context) {
    if (_granted == null) {
      return const Scaffold(backgroundColor: Colors.black);
    }
    if (_granted == false) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'PERMISSIONS REQUIRED\nCAMERA / MIC / GALLERY',
                  textAlign: TextAlign.center,
                  style: OsdText.style(size: 24),
                ),
                const SizedBox(height: 24),
                _RetroButton(
                  label: 'OPEN SETTINGS',
                  width: 200,
                  onTap: () async {
                    await openAppSettings();
                    _request();
                  },
                ),
              ],
            ),
          ),
        ),
      );
    }
    return ChangeNotifierProvider(
      create: (_) => CameraService()..init(),
      child: const CameraTestScreen(),
    );
  }
}

/// Pantalla minima de prueba: preview + modo + obturador + flip.
/// Se reemplaza en las siguientes fases por el visor completo con OSD.
class CameraTestScreen extends StatefulWidget {
  const CameraTestScreen({super.key});

  @override
  State<CameraTestScreen> createState() => _CameraTestScreenState();
}

class _CameraTestScreenState extends State<CameraTestScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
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
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          backgroundColor: OsdColors.plastic,
          shape: const RoundedRectangleBorder(),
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
        _toast(path != null ? 'VIDEO SAVED' : (s.error ?? 'ERROR'));
      } else if (s.error != null) {
        _toast(s.error!);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<CameraService>();
    final c = s.controller;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (s.isReady && c != null)
            ClipRect(
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  // Portrait: el previewSize viene en landscape.
                  width: c.value.previewSize!.height,
                  height: c.value.previewSize!.width,
                  child: CameraPreview(c),
                ),
              ),
            )
          else
            Center(
              child: Text(
                s.error ?? 'LOADING...',
                textAlign: TextAlign.center,
                style: OsdText.style(size: 24),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _RetroButton(
                      label: s.mode == CaptureMode.photo ? 'PHOTO' : 'VIDEO',
                      width: 88,
                      onTap: () => s.setMode(s.mode == CaptureMode.photo
                          ? CaptureMode.video
                          : CaptureMode.photo),
                    ),
                    _RetroButton(
                      label: s.mode == CaptureMode.photo
                          ? 'SHOT'
                          : (s.isRecording ? 'STOP' : 'REC'),
                      width: 96,
                      face: s.isRecording
                          ? OsdColors.recRed
                          : OsdColors.plastic,
                      onTap: () => _onShutter(s),
                    ),
                    _RetroButton(
                      label: 'FLIP',
                      width: 88,
                      onTap: s.switchCamera,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Boton fisico simulado: bisel 2px, sombra dura, se "hunde" al presionar.
class _RetroButton extends StatefulWidget {
  const _RetroButton({
    required this.label,
    required this.onTap,
    this.width = 88,
    this.face = OsdColors.plastic,
  });

  final String label;
  final VoidCallback onTap;
  final double width;
  final Color face;

  @override
  State<_RetroButton> createState() => _RetroButtonState();
}

class _RetroButtonState extends State<_RetroButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: Container(
        width: widget.width,
        height: 44,
        alignment: Alignment.center,
        decoration: _down
            ? OsdBevel.pressed(face: widget.face)
            : OsdBevel.raised(face: widget.face),
        child: Text(widget.label, style: OsdText.button(size: 22)),
      ),
    );
  }
}