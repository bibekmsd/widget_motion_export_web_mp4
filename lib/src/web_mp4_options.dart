/// Whether the browser should encode on the GPU or the CPU.
enum WebMp4Acceleration {
  /// Let the browser choose. The default.
  noPreference('no-preference'),

  /// Prefer the hardware encoder, which is faster but may not support
  /// every size.
  preferHardware('prefer-hardware'),

  /// Prefer the software encoder, which supports more sizes.
  preferSoftware('prefer-software');

  const WebMp4Acceleration(this.webName);

  /// The WebCodecs `HardwareAcceleration` value.
  final String webName;
}

/// An MP4 export failed in the browser's encoder.
class WebMp4Exception implements Exception {
  /// Creates the exception.
  const WebMp4Exception(this.message, {this.code, this.cause});

  /// What went wrong, for logs.
  final String message;

  /// A short machine-readable reason: `unsupportedPlatform` (not a web
  /// build), `unsupportedBrowser` (no WebCodecs), `codecUnsupported` (no
  /// H.264 encoder for this size and frame rate), `encodeFailed` or
  /// `cancelled`.
  final String? code;

  /// The underlying error, if any.
  final Object? cause;

  @override
  String toString() =>
      'WebMp4Exception${code == null ? '' : '($code)'}: $message';
}
