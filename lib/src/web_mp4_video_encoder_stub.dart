import 'dart:typed_data';

import 'package:widget_motion_export/widget_motion_export.dart';

import 'avc_codec.dart';
import 'web_mp4_options.dart';

/// Stands in for the WebCodecs encoder outside the web: [isSupported] is
/// `false` and [start] throws a [WebMp4Exception] (`unsupportedPlatform`).
class WebMp4VideoEncoder implements MotionVideoEncoder {
  /// Creates an encoder. See the web implementation for the options.
  WebMp4VideoEncoder({
    this.bitRate,
    this.keyFrameInterval = const Duration(seconds: 2),
    this.acceleration = WebMp4Acceleration.noPreference,
    this.onFrameEncoded,
  }) {
    final rate = bitRate;
    if (rate != null && rate <= 0) {
      throw RangeError.value(rate, 'bitRate', 'must be positive');
    }
    if (keyFrameInterval <= Duration.zero) {
      throw RangeError.value(
        keyFrameInterval.inMicroseconds,
        'keyFrameInterval',
        'must be positive',
      );
    }
  }

  /// Always `false` outside the web.
  static bool get isSupported => false;

  /// Always `false` outside the web.
  static Future<bool> canEncode({
    required int width,
    required int height,
    int fps = 30,
    WebMp4Acceleration acceleration = WebMp4Acceleration.noPreference,
  }) async => false;

  /// The bit rate used when none is given.
  static int defaultBitRateFor(int width, int height, int fps) =>
      defaultBitRate(width, height, fps);

  /// The bit rate in bits per second, or `null` for the default.
  final int? bitRate;

  /// The longest stretch between key frames.
  final Duration keyFrameInterval;

  /// Whether to prefer the hardware or the software encoder.
  final WebMp4Acceleration acceleration;

  /// Called with the number of frames encoded so far and the total.
  final void Function(int encoded, int total)? onFrameEncoded;

  @override
  String get mimeType => 'video/mp4';

  /// Always `null` outside the web.
  String? get codecUsed => null;

  /// Always `null` outside the web.
  int? get encodedWidth => null;

  /// Always `null` outside the web.
  int? get encodedHeight => null;

  static const _unsupported = WebMp4Exception(
    'WebMp4VideoEncoder only works in web builds. Use '
    'widget_motion_export_mp4 on Android, iOS and macOS.',
    code: 'unsupportedPlatform',
  );

  @override
  Future<void> start({
    required int width,
    required int height,
    required int fps,
    required int totalFrames,
  }) async => throw _unsupported;

  @override
  Future<void> addFrame(Uint8List rgbaBytes, Duration timestamp) async =>
      throw _unsupported;

  @override
  Future<Uint8List> finish() async => throw _unsupported;

  @override
  Future<void> cancel() async {}
}
