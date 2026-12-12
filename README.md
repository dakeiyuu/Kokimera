<p align="center">
  <img src="assets/icon/kokimera.png" width="180" alt="Kokimera logo">
</p>

<h1 align="center">Kokimera</h1>

<p align="center">
  A mobile camera app inspired by the handycams and digital cameras of 2000–2010.<br>
  Photos and videos with retro filters, processed audio and the classic on-screen display burned into the image.
</p>

<p align="center">Built with Flutter.</p>

## Features

- Photo and video, with rear and front cameras.
- Take photos while recording.
- Switch cameras while recording; the clips are merged into a single video.
- Zoom with hold-to-zoom buttons and a sliding bar.
- Camcorder HUD: REC, timer, battery, time and date.
- Editable date, so you can stamp your shots with any year.
- Interface and captures adapt when you rotate the phone.
- Flash works as a continuous light.
- Save progress shown as a percentage, with camera and flash turned off to save battery.

## Filters

| Filter | Image | Audio (video) |
|---|---|---|
| Normal | Unchanged | Unchanged |
| Night | Greenish tone and boosted exposure | Unchanged |
| Sepia | Sepia | Unchanged |
| B&W | Black and white | Unchanged |
| Vintage | Old tape with scanlines and glitches | Muffled, wobbly, with hiss |
| Lowres 1 | Slightly low resolution | Slightly muffled |
| Lowres 2 | Medium low resolution | Cheap recorder |
| Lowres 3 | Very low resolution with choppy frames | Bad signal, with dropouts |
| Pixel | Pixel art with fewer colors | 8-bit |
| Noise 1 | Heavy grain | Loud hiss |
| Noise 2 | Soft grain | Soft hiss |

The live preview is an approximation. The final result is processed with FFmpeg when saving. Videos are saved as MP4 at up to 720p.

## Getting started

You need Flutter 3.44 or later and a physical device (Android 7.0 or later).

```bash
git clone https://github.com/dakeiyuu/Kokimera.git
cd Kokimera
flutter pub get
flutter run
```

To build an APK that works on most Android phones:

```bash
flutter build apk --release
```

The APK will be in `build/app/outputs/flutter-apk/app-release.apk`.

The app asks for camera, microphone and gallery permissions.

## Project structure

```
lib/
├── main.dart                  Startup and permissions
├── core/theme/                HUD colors and typography
├── features/camera/
│   ├── viewfinder_screen.dart Main screen and controls
│   ├── camera_service.dart    Capture, recording and zoom
│   ├── view_filter.dart       Filter definitions
│   ├── filter_preview.dart    Live effects
│   ├── hud_renderer.dart      HUD on photos and videos
│   └── video_merger.dart      FFmpeg processing
└── services/
    └── device_tilt.dart       Accelerometer-based orientation
```

## Built with

Flutter, [camera](https://pub.dev/packages/camera), [ffmpeg_kit_flutter_new](https://pub.dev/packages/ffmpeg_kit_flutter_new), [sensors_plus](https://pub.dev/packages/sensors_plus), [provider](https://pub.dev/packages/provider) and [gal](https://pub.dev/packages/gal).
