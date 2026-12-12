import 'package:flutter/widgets.dart';

import 'package:kokimera_v1/features/camera/filter_preview.dart';

enum ViewFilter {
  normal,
  night,
  sepia,
  bw,
  vintage,
  lowRes1,
  lowRes2,
  lowRes3,
  pixel,
  noise1,
  noise2,
}

String _glitchBoxes(bool vertical) {
  const boxes = <List<Object>>[
    [0.18, 0.12, 0.09, 'white@0.85', 0],
    [0.55, 0.27, 0.12, 'white@0.75', 7],
    [0.32, 0.41, 0.06, '0xFF77FF@0.75', 14],
    [0.70, 0.55, 0.10, 'white@0.85', 21],
    [0.08, 0.68, 0.14, '0x77FFFF@0.7', 5],
    [0.48, 0.79, 0.07, 'white@0.85', 12],
    [0.78, 0.90, 0.11, 'white@0.75', 3],
    [0.40, 0.05, 0.08, 'white@0.8', 18],
    [0.62, 0.48, 0.05, '0xFF77FF@0.7', 25],
  ];
  return boxes
      .map(
        (b) => 'drawbox='
            '${vertical ? 'x=iw*${b[1]}:y=ih*${b[0]}:w=iw/260:h=ih*${b[2]}' : 'x=iw*${b[0]}:y=ih*${b[1]}:w=iw*${b[2]}:h=ih/260'}:'
            "color=${b[3]}:t=fill:enable='lt(mod(n+${b[4]},30),15)'",
      )
      .join(',');
}

/// Lineas y glitches del VINTAGE. [vertical] se usa cuando el cuadro quedo
/// en retrato pero el celular estaba acostado, para que se vean horizontales.
String vintageLines({required bool vertical}) {
  final grid = vertical
      ? 'drawgrid=w=iw/200:h=ih:t=iw/800:c=black@0.12'
      : 'drawgrid=w=iw:h=ih/200:t=ih/800:c=black@0.12';
  return '$grid,${_glitchBoxes(vertical)}';
}

/// Mezcla un siseo de fondo: entra por [aa] y sale por [a].
String _withHiss(String effect, String color, double level) =>
    '[aa]$effect[fx];'
    'anoisesrc=r=44100:c=$color:a=$level,'
    'aformat=sample_fmts=fltp:channel_layouts=stereo[hiss];'
    '[fx][hiss]amix=inputs=2:duration=first:normalize=0[a]';

extension ViewFilterX on ViewFilter {
  String get label {
    switch (this) {
      case ViewFilter.normal:
        return 'NORMAL';
      case ViewFilter.night:
        return 'NIGHT';
      case ViewFilter.sepia:
        return 'SEPIA';
      case ViewFilter.bw:
        return 'B&W';
      case ViewFilter.vintage:
        return 'VINTAGE';
      case ViewFilter.lowRes1:
        return 'LOWRES 1';
      case ViewFilter.lowRes2:
        return 'LOWRES 2';
      case ViewFilter.lowRes3:
        return 'LOWRES 3';
      case ViewFilter.pixel:
        return 'PIXEL';
      case ViewFilter.noise1:
        return 'NOISE 1';
      case ViewFilter.noise2:
        return 'NOISE 2';
    }
  }

  bool get boostsExposure => this == ViewFilter.night;

  ColorFilter? get colorFilter {
    switch (this) {
      case ViewFilter.normal:
        return null;
      case ViewFilter.night:
        return const ColorFilter.matrix(<double>[
          0.2899, 0.1341, 0.0135, 0, 0,
          0.1595, 0.7864, 0.0542, 0, 8,
          0.0319, 0.1073, 0.2608, 0, 0,
          0, 0, 0, 1, 0,
        ]);
      case ViewFilter.sepia:
        return const ColorFilter.matrix(<double>[
          0.393, 0.769, 0.189, 0, 0,
          0.349, 0.686, 0.168, 0, 0,
          0.272, 0.534, 0.131, 0, 0,
          0, 0, 0, 1, 0,
        ]);
      case ViewFilter.bw:
        return const ColorFilter.matrix(<double>[
          0.2126, 0.7152, 0.0722, 0, 0,
          0.2126, 0.7152, 0.0722, 0, 0,
          0.2126, 0.7152, 0.0722, 0, 0,
          0, 0, 0, 1, 0,
        ]);
      case ViewFilter.vintage:
        return const ColorFilter.matrix(<double>[
          1.10, 0.08, 0.00, 0, 26,
          0.02, 0.88, 0.04, 0, 8,
          0.05, 0.08, 1.00, 0, 30,
          0, 0, 0, 1, 0,
        ]);
      case ViewFilter.lowRes1:
      case ViewFilter.lowRes2:
      case ViewFilter.lowRes3:
        return const ColorFilter.matrix(<double>[
          0.9436, 0.1602, 0.0161, 0, -14,
          0.0476, 1.0562, 0.0161, 0, -14,
          0.0476, 0.1602, 0.9121, 0, -14,
          0, 0, 0, 1, 0,
        ]);
      case ViewFilter.pixel:
        return const ColorFilter.matrix(<double>[
          1.669, -0.2897, -0.0293, 0, -45,
          -0.0861, 1.4653, -0.0293, 0, -45,
          -0.0861, -0.2897, 1.7257, 0, -45,
          0, 0, 0, 1, 0,
        ]);
      case ViewFilter.noise1:
      case ViewFilter.noise2:
        return const ColorFilter.matrix(<double>[
          1.3166, -0.1967, -0.0199, 0, -13,
          -0.0585, 1.1783, -0.0199, 0, -13,
          -0.0585, -0.1967, 1.3551, 0, -13,
          0, 0, 0, 1, 0,
        ]);
    }
  }

  String? get ffmpegChain {
    switch (this) {
      case ViewFilter.normal:
        return null;
      case ViewFilter.night:
        return 'colorchannelmixer='
            'rr=0.2899:rg=0.1341:rb=0.0135:'
            'gr=0.1595:gg=0.7864:gb=0.0542:'
            'br=0.0319:bg=0.1073:bb=0.2608,'
            'lutrgb=g=val+8';
      case ViewFilter.sepia:
        return 'colorchannelmixer='
            'rr=0.393:rg=0.769:rb=0.189:'
            'gr=0.349:gg=0.686:gb=0.168:'
            'br=0.272:bg=0.534:bb=0.131';
      case ViewFilter.bw:
        return 'colorchannelmixer='
            'rr=0.2126:rg=0.7152:rb=0.0722:'
            'gr=0.2126:gg=0.7152:gb=0.0722:'
            'br=0.2126:bg=0.7152:bb=0.0722';
      case ViewFilter.vintage:
        return 'scale={FW:480}:{FH:480}:flags=area,'
            'eq=saturation=1.1:contrast=0.88:brightness=0.06:gamma=1.15,'
            'colorchannelmixer=rr=1.08:rg=0.06:gg=0.88:bb=1.0:br=0.05:bg=0.06,'
            "curves=all='0/0.1 0.5/0.55 1/1',"
            'chromashift=crh=5:cbh=-5,'
            'gblur=sigma=0.8:steps=1,'
            'noise=alls=14:allf=t+u,'
            'vignette=PI/5,'
            'scale={W}:{H}:flags=bicubic,'
            '{LINES}';
      case ViewFilter.lowRes1:
        return 'scale={FW:360}:{FH:360}:flags=area,'
            'eq=saturation=0.92:contrast=1.05,'
            'gblur=sigma=0.7:steps=1,'
            'noise=alls=12:allf=t+u,'
            'vignette=PI/4.5,'
            'scale={W}:{H}:flags=bicubic';
      case ViewFilter.lowRes2:
        return 'scale={FW:180}:{FH:180}:flags=area,'
            'eq=saturation=0.85:contrast=1.08:brightness=-0.02,'
            'gblur=sigma=1.1:steps=1,'
            'noise=alls=22:allf=t+u,'
            'vignette=PI/3.2,'
            'scale={W}:{H}:flags=bicubic';
      case ViewFilter.lowRes3:
        return 'scale={FW:96}:{FH:96}:flags=area,'
            'eq=saturation=0.75:contrast=1.12:brightness=-0.02,'
            'noise=alls=24:allf=t+u,'
            'vignette=PI/3,'
            'scale={W}:{H}:flags=neighbor';
      case ViewFilter.pixel:
        return 'scale={FW:180}:{FH:180}:flags=area,'
            'eq=saturation=1.3:contrast=1.1,'
            'format=gbrp,'
            "lutrgb=r='clip(floor(val/32+0.5)*32,0,255)':"
            "g='clip(floor(val/32+0.5)*32,0,255)':"
            "b='clip(floor(val/32+0.5)*32,0,255)',"
            'scale={W}:{H}:flags=neighbor';
      case ViewFilter.noise1:
        return 'scale={FW:400}:{FH:400}:flags=area,'
            'eq=saturation=1.3:contrast=1.12,'
            'format=gbrp,'
            'noise=alls=100:allf=t+u,'
            'scale={W}:{H}:flags=bilinear';
      case ViewFilter.noise2:
        return 'scale={FW:720}:{FH:720}:flags=area,'
            'eq=saturation=1.1:contrast=1.05,'
            'format=gbrp,'
            'noise=alls=34:allf=t+u,'
            'scale={W}:{H}:flags=bilinear';
    }
  }

  /// Cadena para video: LOWRES 3 ademas graba con los cuadros cortados.
  String? get videoChain => this == ViewFilter.lowRes3
      ? 'fps=7,$ffmpegChain,fps=30'
      : ffmpegChain;

  /// Efecto de audio del video. Entra por [aa] y sale por [a].
  String? get audioGraph {
    switch (this) {
      case ViewFilter.normal:
      case ViewFilter.night:
      case ViewFilter.sepia:
      case ViewFilter.bw:
        return null;
      // Cinta vieja: sin graves ni agudos, tono que tiembla y siseo.
      case ViewFilter.vintage:
        return _withHiss(
          'highpass=f=220,lowpass=f=4500,vibrato=f=5:d=0.15',
          'pink',
          0.025,
        );
      case ViewFilter.lowRes1:
        return '[aa]aresample=16000,lowpass=f=6000,aresample=44100[a]';
      case ViewFilter.lowRes2:
        return '[aa]highpass=f=200,aresample=11025,'
            'acrusher=bits=9:mode=log:mix=0.5,aresample=44100[a]';
      // Como llamada con mala senal, con pequenos cortes.
      case ViewFilter.lowRes3:
        return '[aa]highpass=f=350,lowpass=f=2800,aresample=8000,'
            'acrusher=bits=6:mode=log:mix=0.7,'
            "volume='if(lt(mod(t,0.43),0.36),1,0.2)':eval=frame,"
            'aresample=44100[a]';
      // Sonido de videojuego de 8 bits.
      case ViewFilter.pixel:
        return '[aa]acrusher=bits=6:samples=8:mode=lin:mix=0.85,'
            'lowpass=f=7000[a]';
      case ViewFilter.noise1:
        return _withHiss('highpass=f=150,lowpass=f=5000', 'white', 0.06);
      case ViewFilter.noise2:
        return _withHiss('lowpass=f=9000', 'white', 0.02);
    }
  }

  Widget wrapPreview(Widget child, {bool sideways = false}) {
    Widget out = child;
    switch (this) {
      case ViewFilter.vintage:
        out = FilterPreview(
          key: ValueKey<ViewFilter>(this),
          blur: 0.9,
          scanlineGap: 3,
          scanlineAlpha: 0.14,
          vignette: 0.4,
          noiseAlpha: 0.18,
          glitch: true,
          sideways: sideways,
          child: out,
        );
      case ViewFilter.lowRes1:
        out = FilterPreview(
          key: ValueKey<ViewFilter>(this),
          pixelCells: 360,
          blur: 0.6,
          vignette: 0.3,
          noiseAlpha: 0.1,
          child: out,
        );
      case ViewFilter.lowRes2:
        out = FilterPreview(
          key: ValueKey<ViewFilter>(this),
          pixelCells: 180,
          blur: 1.2,
          vignette: 0.55,
          noiseAlpha: 0.22,
          child: out,
        );
      case ViewFilter.lowRes3:
        out = FilterPreview(
          key: ValueKey<ViewFilter>(this),
          pixelCells: 96,
          vignette: 0.55,
          noiseAlpha: 0.24,
          child: out,
        );
      case ViewFilter.pixel:
        out = FilterPreview(
          key: ValueKey<ViewFilter>(this),
          pixelCells: 180,
          pixelLevels: 9,
          child: out,
        );
      case ViewFilter.noise1:
        out = FilterPreview(
          key: ValueKey<ViewFilter>(this),
          noiseAlpha: 0.55,
          colorNoise: true,
          child: out,
        );
      case ViewFilter.noise2:
        out = FilterPreview(
          key: ValueKey<ViewFilter>(this),
          noiseAlpha: 0.22,
          colorNoise: true,
          child: out,
        );
      case ViewFilter.normal:
      case ViewFilter.night:
      case ViewFilter.sepia:
      case ViewFilter.bw:
        break;
    }
    final matrix = colorFilter;
    if (matrix != null) {
      out = ColorFiltered(colorFilter: matrix, child: out);
    }
    return out;
  }

  ViewFilter get next =>
      ViewFilter.values[(index + 1) % ViewFilter.values.length];
}