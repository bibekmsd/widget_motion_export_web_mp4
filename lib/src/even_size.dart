import 'dart:typed_data';

/// The smallest even number at least [n].
int evenUp(int n) => n.isOdd ? n + 1 : n;

/// Copies [rgba], [width] x [height], into [out], [outWidth] x
/// [outHeight], which is at most one pixel larger in each direction, and
/// fills the extra column and row with the nearest edge pixels.
Uint8List padRgba(
  Uint8List rgba,
  int width,
  int height,
  int outWidth,
  int outHeight,
  Uint8List out,
) {
  assert(outWidth >= width && outWidth <= width + 1);
  assert(outHeight >= height && outHeight <= height + 1);
  final rowBytes = width * 4;
  final outRowBytes = outWidth * 4;
  for (var y = 0; y < outHeight; y++) {
    final src = (y < height ? y : height - 1) * rowBytes;
    final dst = y * outRowBytes;
    out.setRange(dst, dst + rowBytes, rgba, src);
    if (outWidth > width) {
      out.setRange(
        dst + rowBytes,
        dst + rowBytes + 4,
        rgba,
        src + rowBytes - 4,
      );
    }
  }
  return out;
}
