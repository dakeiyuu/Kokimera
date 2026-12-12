import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:kokimera_v1/core/theme/osd_theme.dart';
import 'package:kokimera_v1/features/camera/camera_service.dart';
import 'package:kokimera_v1/features/camera/viewfinder_screen.dart';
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
      child: const ViewfinderScreen(),
    );
  }
}

/// Boton fisico simulado para la pantalla de permisos: bisel 2px, sombra
/// dura, se "hunde" al presionar.
class _RetroButton extends StatefulWidget {
  const _RetroButton({
    required this.label,
    required this.onTap,
    this.width = 88,
  });

  final String label;
  final VoidCallback onTap;
  final double width;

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
        decoration: _down ? OsdBevel.pressed() : OsdBevel.raised(),
        child: Text(widget.label, style: OsdText.button(size: 22)),
      ),
    );
  }
}