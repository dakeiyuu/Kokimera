import 'package:flutter/painting.dart';

enum ViewFilter { normal, night, sepia, bw, old, lowQ, pixel }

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
      case ViewFilter.old:
        return 'OLD';
      case ViewFilter.lowQ:
        return 'LOW Q';
      case ViewFilter.pixel:
        return 'PIXEL';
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
      case ViewFilter.old:
        return const ColorFilter.matrix(<double>[
          0.483, 0.350, 0.086, 0, 31,
          0.159, 0.617, 0.077, 0, 31,
          0.124, 0.243, 0.364, 0, 31,
          0, 0, 0, 1, 0,
        ]);
      case ViewFilter.lowQ:
        return const ColorFilter.matrix(<double>[
          0.9689, 0.1645, 0.0166, 0, -14,
          0.0489, 1.0845, 0.0166, 0, -14,
          0.0489, 0.1645, 0.9366, 0, -14,
          0, 0, 0, 1, 0,
        ]);
      case ViewFilter.pixel:
        return const ColorFilter.matrix(<double>[
          1.2501, -0.1544, -0.0156, 0, -10,
          -0.0459, 1.1416, -0.0156, 0, -10,
          -0.0459, -0.1544, 1.2804, 0, -10,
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
      case ViewFilter.old:
        return 'colorchannelmixer='
            'rr=0.636:rg=0.461:rb=0.113:'
            'gr=0.209:gg=0.812:gb=0.101:'
            'br=0.163:bg=0.320:bb=0.479,'
            "curves=all='0/0.12 0.5/0.52 1/0.88',"
            'gblur=sigma=0.7:steps=1,'
            'noise=alls=18:allf=t+u,'
            'vignette=PI/4';
      case ViewFilter.lowQ:
        return 'scale={FW:240}:{FH:240}:flags=bilinear,'
            'scale={W}:{H}:flags=bicubic,'
            'eq=saturation=0.8:contrast=1.15:brightness=0.02,'
            'lutrgb=r=trunc(val/16)*16:g=trunc(val/16)*16:b=trunc(val/16)*16,'
            'noise=alls=14:allf=t+u,'
            'unsharp=5:5:0.9';
      case ViewFilter.pixel:
        return 'scale={FW:64}:{FH:64}:flags=area,'
            'scale={W}:{H}:flags=neighbor,'
            'eq=saturation=1.2:contrast=1.08';
    }
  }

  ViewFilter get next =>
      ViewFilter.values[(index + 1) % ViewFilter.values.length];
}