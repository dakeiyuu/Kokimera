import 'package:flutter/painting.dart';

enum ViewFilter { normal, night, sepia, bw }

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
    }
  }

  ViewFilter get next =>
      ViewFilter.values[(index + 1) % ViewFilter.values.length];
}