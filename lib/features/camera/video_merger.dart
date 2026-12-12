import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:ffmpeg_kit_flutter_new/stream_information.dart';
import 'package:flutter/foundation.dart';
import 'package:kokimera_v1/features/camera/hud_renderer.dart';
import 'package:kokimera_v1/features/camera/view_filter.dart';
import 'package:path_provider/path_provider.dart';

class _VideoSize {
  const _VideoSize(this.width, this.height);

  final int width;
  final int height;

  int get area => width * height;
}

class VideoMerger {
  static const int _fps = 30;
  static const int _photoMaxSide = 2560;
  static const _VideoSize _fallbackSize = _VideoSize(1080, 1920);

  static int _rotationOf(StreamInformation stream) {
    final props = stream.getAllProperties();
    if (props == null) return 0;
    var raw = 0;

    final tags = props['tags'];
    if (tags is Map && tags['rotate'] != null) {
      raw = int.tryParse('${tags['rotate']}') ?? 0;
    }

    final sideData = props['side_data_list'];
    if (sideData is List) {
      for (final item in sideData) {
        if (item is Map && item['rotation'] != null) {
          raw = (num.tryParse('${item['rotation']}') ?? 0).round();
        }
      }
    }
    return ((raw % 360) + 360) % 360;
  }

  static Future<_VideoSize?> _probe(String path) async {
    try {
      final session = await FFprobeKit.getMediaInformation(path);
      final info = session.getMediaInformation();
      if (info == null) return null;
      final streams = info.getStreams();
      for (final stream in streams) {
        if (stream.getType() != 'video') continue;
        var width = stream.getWidth();
        var height = stream.getHeight();
        if (width == null || height == null) continue;
        final rotation = _rotationOf(stream);
        if (rotation == 90 || rotation == 270) {
          final swap = width;
          width = height;
          height = swap;
        }
        return _VideoSize(width, height);
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  static Future<double?> _duration(String path) async {
    try {
      final session = await FFprobeKit.getMediaInformation(path);
      final info = session.getMediaInformation();
      final raw = info?.getDuration();
      if (raw == null) return null;
      return double.tryParse(raw);
    } catch (_) {
      return null;
    }
  }

  static int _even(int value) => value.isOdd ? value - 1 : value;

  /// La app esta bloqueada en vertical, asi que si el cuadro salio vertical
  /// con el celular acostado, hay que girarlo.
  static String? _turnFor(_VideoSize size, int quarter) {
    if (quarter.isEven || size.height <= size.width) return null;
    return quarter == 1 ? 'transpose=2' : 'transpose=1';
  }

  /// Tamano real de una foto con la orientacion EXIF, sin decodificarla
  /// completa: el tamano sale del encabezado y la orientacion de una mini copia.
  static Future<_VideoSize?> _photoSize(String path) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromFilePath(path);
      final header = await ui.ImageDescriptor.encoded(buffer);
      final long = math.max(header.width, header.height);
      final short = math.min(header.width, header.height);
      header.dispose();
      buffer.dispose();

      final codec = await ui.instantiateImageCodec(
        await File(path).readAsBytes(),
        targetWidth: 64,
      );
      final thumb = (await codec.getNextFrame()).image;
      final portrait = thumb.height > thumb.width;
      thumb.dispose();
      codec.dispose();
      return portrait ? _VideoSize(short, long) : _VideoSize(long, short);
    } catch (_) {
      return null;
    }
  }

  static String _resolveChain(
    String chain,
    int width,
    int height,
    bool sideways,
  ) {
    final short = math.min(width, height);
    final lines = vintageLines(vertical: sideways && height > width);
    final sized = chain
        .replaceAll('{LINES}', lines)
        .replaceAll('{W}', '$width')
        .replaceAll('{H}', '$height');
    return sized.replaceAllMapped(RegExp(r'\{F([WH]):(\d+)\}'), (m) {
      final target = int.parse(m.group(2)!);
      final base = m.group(1) == 'W' ? width : height;
      final even = (base * target / short / 2).round() * 2;
      return '${even < 2 ? 2 : even}';
    });
  }

  static List<String> _encoderArgs(String encoder, int bitrate) {
    return [
      '-c:v', encoder,
      // Muchos celulares (Exynos) solo aceptan nv12.
      if (encoder == 'h264_mediacodec') ...['-pix_fmt', 'nv12'],
      if (encoder == 'libx264') ...['-preset', 'ultrafast'],
      '-b:v', '$bitrate',
    ];
  }

  static List<String> _args({
    required List<String> clips,
    required _VideoSize size,
    required String encoder,
    required String output,
    String? colorChain,
    String? hudPattern,
    String? audioGraph,
    List<String?> turns = const [],
  }) {
    final args = <String>['-y'];
    for (final clip in clips) {
      args.addAll(['-i', clip]);
    }
    if (hudPattern != null) {
      args.addAll(['-framerate', '1', '-start_number', '0', '-i', hudPattern]);
    }

    final filters = StringBuffer();
    final labels = StringBuffer();
    for (var i = 0; i < clips.length; i++) {
      filters.write(
        '[$i:v]${i < turns.length && turns[i] != null ? '${turns[i]},' : ''}'
        'scale=${size.width}:${size.height}'
        ':force_original_aspect_ratio=increase,'
        'crop=${size.width}:${size.height},setsar=1,fps=$_fps,'
        'format=yuv420p[v$i];',
      );
      filters.write(
        '[$i:a]aresample=44100,'
        'aformat=sample_fmts=fltp:channel_layouts=stereo[a$i];',
      );
      labels.write('[v$i][a$i]');
    }

    if (colorChain == null && hudPattern == null) {
      final a = audioGraph == null ? 'a' : 'aa';
      filters.write('${labels}concat=n=${clips.length}:v=1:a=1[v][$a]');
    } else {
      final a = audioGraph == null ? 'a' : 'aa';
      filters.write('${labels}concat=n=${clips.length}:v=1:a=1[cc][$a]');
      var label = 'cc';
      if (colorChain != null) {
        final out = hudPattern == null ? 'v' : 'cf';
        filters.write(';[$label]$colorChain,format=yuv420p[$out]');
        label = out;
      }
      if (hudPattern != null) {
        filters.write(
          ';[$label][${clips.length}:v]'
          'overlay=0:0:format=auto:eof_action=repeat,format=yuv420p[v]',
        );
      }
    }

    if (audioGraph != null) filters.write(';$audioGraph');

    final bitrate =
        (size.area * _fps * 0.18).round().clamp(4000000, 60000000).toInt();

    args.addAll(['-filter_complex', filters.toString()]);
    args.addAll(['-map', '[v]', '-map', '[a]']);
    args.addAll(_encoderArgs(encoder, bitrate));
    args.addAll(['-c:a', 'aac', '-b:a', '192k']);
    args.addAll(['-movflags', '+faststart']);
    if (hudPattern != null) args.add('-shortest');
    args.add(output);
    return args;
  }

  /// El codificador que ya funciono en este celular.
  static String? _goodEncoder;

  /// Siempre sale un .mp4. libx264 y mpeg4 solo son respaldos por si el celular no
  /// puede con el primero.
  static List<String> _encoders() {
    final all = [
      defaultTargetPlatform == TargetPlatform.iOS
          ? 'h264_videotoolbox'
          : 'h264_mediacodec',
      'libx264',
      'mpeg4',
    ];
    final good = _goodEncoder;
    if (good == null) return all;
    return [good, ...all.where((e) => e != good)];
  }

  static Future<bool> _writeHudFrame(
    Directory folder,
    _VideoSize size,
    HudSource hud,
    int second,
  ) async {
    try {
      final bytes =
          await HudRenderer.png(size.width, size.height, hud.at(second));
      if (bytes == null) return false;
      final name = second.toString().padLeft(5, '0');
      await File('${folder.path}/hud_$name.png').writeAsBytes(bytes);
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<Directory?> _renderHudSequence(
    _VideoSize size,
    HudSource hud,
    int seconds,
    void Function(double)? onProgress,
  ) async {
    final base = await getTemporaryDirectory();
    final folder = Directory(
      '${base.path}/kokimera_hud_${DateTime.now().millisecondsSinceEpoch}',
    );
    try {
      await folder.create(recursive: true);
      // Se dibujan varios a la vez para no esperar uno por uno.
      const batch = 4;
      for (var start = 0; start < seconds; start += batch) {
        final done = await Future.wait([
          for (var i = start; i < math.min(start + batch, seconds); i++)
            _writeHudFrame(folder, size, hud, i),
        ]);
        if (done.contains(false)) {
          await _deleteDir(folder);
          return null;
        }
        // El HUD cuenta como el primer 10 %.
        onProgress?.call(0.1 * math.min(start + batch, seconds) / seconds);
      }
      return folder;
    } catch (_) {
      await _deleteDir(folder);
      return null;
    }
  }

  static Future<void> _deleteDir(Directory dir) async {
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {
      return;
    }
  }

  static Future<String?> merge(
    List<String> clips, {
    String? colorChain,
    HudSource? hud,
    String? audioGraph,
    int quarter = 0,
    void Function(double)? onProgress,
  }) async {
    if (clips.isEmpty) return null;
    if (clips.length == 1 &&
        colorChain == null &&
        hud == null &&
        audioGraph == null) {
      return clips.first;
    }

    var best = _fallbackSize;
    var bestArea = 0;
    final turns = <String?>[];
    for (final clip in clips) {
      var size = await _probe(clip);
      final turn = size == null ? null : _turnFor(size, quarter);
      turns.add(turn);
      if (turn != null) size = _VideoSize(size!.height, size.width);
      if (size != null && size.area > bestArea) {
        best = size;
        bestArea = size.area;
      }
    }
    // Los videos se guardan maximo en 720p para que procesen mas rapido.
    final short = math.min(best.width, best.height);
    final k = short > 720 ? 720 / short : 1.0;
    final size = _VideoSize(
      _even((best.width * k).round()),
      _even((best.height * k).round()),
    );
    final resolvedChain = colorChain == null
        ? null
        : _resolveChain(colorChain, size.width, size.height, quarter.isOdd);

    var total = 0.0;
    for (final clip in clips) {
      total += await _duration(clip) ?? 0;
    }
    Directory? hudDir;
    if (hud != null && total > 0) {
      hudDir = await _renderHudSequence(
        size,
        hud,
        total.ceil() + 1,
        onProgress,
      );
    }
    final hudPattern =
        hudDir == null ? null : '${hudDir.path}/hud_%05d.png';

    final dir = await getTemporaryDirectory();
    final output =
        '${dir.path}/kokimera_${DateTime.now().millisecondsSinceEpoch}.mp4';

    try {
      for (final encoder in _encoders()) {
        final args = _args(
          clips: clips,
          size: size,
          encoder: encoder,
          output: output,
          colorChain: resolvedChain,
          hudPattern: hudPattern,
          turns: turns,
          audioGraph: audioGraph,
        );
        try {
          final watch = Stopwatch()..start();
          final finished = Completer<void>();
          final session = await FFmpegKit.executeWithArgumentsAsync(
            args,
            (_) => finished.complete(),
            null,
            (stats) {
              if (total <= 0) return;
              // getTime viene en milisegundos del video ya procesado.
              final done = (stats.getTime() / (total * 1000)).clamp(0.0, 1.0);
              onProgress?.call(0.1 + 0.89 * done);
            },
          );
          await finished.future;
          final code = await session.getReturnCode();
          debugPrint(
            'KOKIMERA $encoder: ${watch.elapsedMilliseconds} ms, codigo $code',
          );
          if (!ReturnCode.isSuccess(code)) {
            final log = await session.getAllLogsAsString() ?? '';
            debugPrint(
              'KOKIMERA ERROR: '
              '${log.substring(math.max(0, log.length - 1500))}',
            );
          }
          final file = File(output);
          if (ReturnCode.isSuccess(code) &&
              await file.exists() &&
              await file.length() > 0) {
            _goodEncoder = encoder;
            return output;
          }
        } catch (_) {
          await cleanup([output]);
          continue;
        }
        await cleanup([output]);
      }
    } finally {
      if (hudDir != null) await _deleteDir(hudDir);
    }
    return null;
  }

  static Future<bool> _runImage(List<String> args, String output) async {
    try {
      final session = await FFmpegKit.executeWithArguments(args);
      final code = await session.getReturnCode();
      final file = File(output);
      if (ReturnCode.isSuccess(code) &&
          await file.exists() &&
          await file.length() > 0) {
        return true;
      }
    } catch (_) {
      await cleanup([output]);
      return false;
    }
    await cleanup([output]);
    return false;
  }

  static Future<String?> filterImage(
    String input,
    String? colorChain, {
    HudSnapshot? hud,
    int quarter = 0,
  }) async {
    if (colorChain == null && hud == null && quarter.isEven) return null;

    final dir = await getTemporaryDirectory();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final output = '${dir.path}/kokimera_photo_$stamp.jpg';

    var size = await _photoSize(input) ?? await _probe(input);
    final steps = <String>[];
    if (size != null) {
      final turn = _turnFor(size, quarter);
      if (turn != null) {
        steps.add(turn);
        size = _VideoSize(size.height, size.width);
      }
      final longSide = math.max(size.width, size.height);
      if (longSide > _photoMaxSide) {
        final k = _photoMaxSide / longSide;
        final w = _even((size.width * k).round());
        final h = _even((size.height * k).round());
        size = _VideoSize(w, h);
        steps.add('scale=$w:$h:flags=bilinear');
      }
    }
    var chain = colorChain;
    if (chain != null && chain.contains('{')) {
      chain = size == null
          ? null
          : _resolveChain(chain, size.width, size.height, quarter.isOdd);
    }
    // LOWRES 3: el corte de cuadros no aplica a una foto.
    chain = chain?.replaceAll(RegExp(r',fps=\d+'), '');
    if (chain != null) steps.add(chain);
    final head = steps.isEmpty ? null : steps.join(',');

    String? hudPath;
    if (hud != null) {
      if (size != null) {
        final bytes = await HudRenderer.png(size.width, size.height, hud);
        if (bytes != null) {
          final file = File('${dir.path}/kokimera_photo_hud_$stamp.png');
          try {
            await file.writeAsBytes(bytes, flush: true);
            hudPath = file.path;
          } catch (_) {
            hudPath = null;
          }
        }
      }
    }

    final attempts = <List<String>>[];
    if (hudPath != null) {
      final graph = head == null
          ? '[0:v][1:v]overlay=0:0:format=auto[o]'
          : '[0:v]$head[c];[c][1:v]overlay=0:0:format=auto[o]';
      attempts.add([
        '-y',
        '-i',
        input,
        '-i',
        hudPath,
        '-filter_complex',
        graph,
        '-map',
        '[o]',
        '-frames:v',
        '1',
        '-q:v',
        '3',
        '-pix_fmt',
        'yuvj420p',
        output,
      ]);
    }
    if (head != null) {
      attempts.add([
        '-y',
        '-i',
        input,
        '-vf',
        head,
        '-frames:v',
        '1',
        '-q:v',
        '3',
        output,
      ]);
    }

    try {
      for (final args in attempts) {
        if (await _runImage(args, output)) return output;
      }
    } finally {
      if (hudPath != null) await cleanup([hudPath]);
    }
    return null;
  }

  static Future<void> cleanup(List<String> paths) async {
    for (final path in paths) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } catch (_) {
        continue;
      }
    }
  }
}