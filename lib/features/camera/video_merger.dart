import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:ffmpeg_kit_flutter_new/stream_information.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class _VideoSize {
  const _VideoSize(this.width, this.height);

  final int width;
  final int height;

  int get area => width * height;
}

class VideoMerger {
  static const int _fps = 30;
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
      final info = await session.getMediaInformation();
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

  static int _even(int value) => value.isOdd ? value - 1 : value;

  static List<String> _encoderArgs(String encoder, int bitrate) {
    return ['-c:v', encoder, '-b:v', '$bitrate'];
  }

  static List<String> _args({
    required List<String> clips,
    required _VideoSize size,
    required String encoder,
    required String output,
    String? colorChain,
  }) {
    final args = <String>['-y'];
    for (final clip in clips) {
      args.addAll(['-i', clip]);
    }

    final filters = StringBuffer();
    final labels = StringBuffer();
    for (var i = 0; i < clips.length; i++) {
      filters.write(
        '[$i:v]scale=${size.width}:${size.height}'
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
    if (colorChain == null) {
      filters.write('${labels}concat=n=${clips.length}:v=1:a=1[v][a]');
    } else {
      filters.write('${labels}concat=n=${clips.length}:v=1:a=1[vc][a];');
      filters.write('[vc]$colorChain,format=yuv420p[v]');
    }

    final bitrate =
        (size.area * _fps * 0.18).round().clamp(4000000, 60000000).toInt();

    args.addAll(['-filter_complex', filters.toString()]);
    args.addAll(['-map', '[v]', '-map', '[a]']);
    args.addAll(_encoderArgs(encoder, bitrate));
    args.addAll(['-c:a', 'aac', '-b:a', '192k']);
    args.addAll(['-movflags', '+faststart', output]);
    return args;
  }

  static List<String> _encoders() {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return ['h264_videotoolbox', 'mpeg4'];
    }
    return ['h264_mediacodec', 'mpeg4'];
  }

  static Future<String?> merge(
    List<String> clips, {
    String? colorChain,
  }) async {
    if (clips.isEmpty) return null;
    if (clips.length == 1 && colorChain == null) return clips.first;

    var best = _fallbackSize;
    var bestArea = 0;
    for (final clip in clips) {
      final size = await _probe(clip);
      if (size != null && size.area > bestArea) {
        best = size;
        bestArea = size.area;
      }
    }
    final size = _VideoSize(_even(best.width), _even(best.height));

    final dir = await getTemporaryDirectory();
    final output =
        '${dir.path}/kokimera_${DateTime.now().millisecondsSinceEpoch}.mp4';

    for (final encoder in _encoders()) {
      final args = _args(
        clips: clips,
        size: size,
        encoder: encoder,
        output: output,
        colorChain: colorChain,
      );
      try {
        final session = await FFmpegKit.executeWithArguments(args);
        final code = await session.getReturnCode();
        final file = File(output);
        if (ReturnCode.isSuccess(code) &&
            await file.exists() &&
            await file.length() > 0) {
          return output;
        }
      } catch (_) {
        await cleanup([output]);
        continue;
      }
      await cleanup([output]);
    }
    return null;
  }

  static Future<String?> filterImage(String input, String colorChain) async {
    final dir = await getTemporaryDirectory();
    final output =
        '${dir.path}/kokimera_photo_${DateTime.now().millisecondsSinceEpoch}.jpg';
    try {
      final session = await FFmpegKit.executeWithArguments([
        '-y',
        '-i',
        input,
        '-vf',
        colorChain,
        '-frames:v',
        '1',
        '-q:v',
        '2',
        output,
      ]);
      final code = await session.getReturnCode();
      final file = File(output);
      if (ReturnCode.isSuccess(code) &&
          await file.exists() &&
          await file.length() > 0) {
        return output;
      }
    } catch (_) {
      await cleanup([output]);
      return null;
    }
    await cleanup([output]);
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