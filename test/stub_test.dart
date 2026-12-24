@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:widget_motion_export/widget_motion_export.dart';
import 'package:widget_motion_export_web_mp4/widget_motion_export_web_mp4.dart';

void main() {
  test('is importable but unsupported outside the web', () async {
    expect(WebMp4VideoEncoder.isSupported, isFalse);
    expect(await WebMp4VideoEncoder.canEncode(width: 64, height: 64), isFalse);
    final encoder = WebMp4VideoEncoder();
    expect(encoder.mimeType, 'video/mp4');
    expect(encoder.codecUsed, isNull);
    expect(WebMp4VideoEncoder.defaultBitRateFor(600, 600, 30), 1620000);
    expect(() => WebMp4VideoEncoder(bitRate: 0), throwsRangeError);
    expect(
      () => WebMp4VideoEncoder(keyFrameInterval: Duration.zero),
      throwsRangeError,
    );
  });

  test('fails an export with unsupportedPlatform', () async {
    final frame = MotionFrame(
      rgba: Uint8List(4 * 4 * 4),
      width: 4,
      height: 4,
      timestamp: Duration.zero,
      duration: const Duration(milliseconds: 100),
    );
    await expectLater(
      const MotionExporter().exportVideo(
        MotionSource.frames([frame]),
        encoder: WebMp4VideoEncoder(),
      ),
      throwsA(
        isA<WebMp4Exception>()
            .having((e) => e.code, 'code', 'unsupportedPlatform')
            .having((e) => e.toString(), 'toString', contains('mp4')),
      ),
    );
  });
}
