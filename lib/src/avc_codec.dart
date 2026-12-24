import 'dart:math' as math;

/// H.264 levels as (`level_idc`, max macroblocks per frame, max
/// macroblocks per second), from Table A-1 of the H.264 specification.
const _levels = [
  (0x1E, 1620, 40500), // 3.0
  (0x1F, 3600, 108000), // 3.1
  (0x20, 5120, 216000), // 3.2
  (0x28, 8192, 245760), // 4.0
  (0x2A, 8704, 522240), // 4.2
  (0x32, 22080, 589824), // 5.0
  (0x33, 36864, 983040), // 5.1
  (0x34, 36864, 2073600), // 5.2
];

/// The lowest H.264 `level_idc` that fits [width] x [height] at [fps], or
/// level 5.2 when none does (the browser then decides).
int avcLevel(int width, int height, int fps) {
  final frameMbs = ((width + 15) ~/ 16) * ((height + 15) ~/ 16);
  for (final (idc, maxFrame, maxRate) in _levels) {
    if (frameMbs <= maxFrame && frameMbs * fps <= maxRate) return idc;
  }
  return _levels.last.$1;
}

/// The `avc1` codec strings to try, best first: High, Main, then
/// Constrained Baseline, which software encoders support.
List<String> avcCodecCandidates(int width, int height, int fps) {
  final level = avcLevel(width, height, fps).toRadixString(16).padLeft(2, '0');
  return ['avc1.6400$level', 'avc1.4d00$level', 'avc1.42e0$level'];
}

/// A bit rate that keeps flat UI animation crisp: 0.15 bits per pixel per
/// frame, at least 250 kbit/s and at most 20 Mbit/s.
int defaultBitRate(int width, int height, int fps) =>
    math.min(20000000, math.max(250000, (width * height * fps * 0.15).round()));
