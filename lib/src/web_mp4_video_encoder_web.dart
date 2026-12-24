import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;
import 'package:widget_motion_export/widget_motion_export.dart';

import 'avc_codec.dart';
import 'even_size.dart';
import 'mp4_muxer.dart';
import 'web_mp4_options.dart';

/// A [MotionVideoEncoder] that writes H.264 MP4 in the browser with
/// WebCodecs, on both the JS and the Wasm web compilers.
///
/// ```dart
/// final result = await const MotionExporter().exportVideo(
///   source,
///   encoder: WebMp4VideoEncoder(),
/// );
/// ```
///
/// Needs a browser with the WebCodecs `VideoEncoder` and an H.264
/// encoder: Chrome and Edge 94+, Safari 16.4+ and Firefox 130+. Check
/// [isSupported] (or [canEncode] for a given size) to hide the option
/// elsewhere. Odd sizes are padded by one row or column of edge pixels.
///
/// Encoding runs off the main thread in the browser. The muxer keeps the
/// encoded video, which is small, in memory until [finish].
///
/// The class can be imported on every platform; outside the web
/// [isSupported] is `false` and [start] throws a [WebMp4Exception].
class WebMp4VideoEncoder implements MotionVideoEncoder {
  /// Creates an encoder.
  ///
  /// [bitRate] is in bits per second; by default it scales with the frame
  /// size (see [defaultBitRateFor]). A key frame is forced every
  /// [keyFrameInterval], so players can seek. [onFrameEncoded] reports
  /// frames as the browser finishes them, which can trail the export's own
  /// progress.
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

  /// Whether this browser has the WebCodecs `VideoEncoder`. A browser
  /// can still lack an H.264 encoder for some sizes: see [canEncode].
  static bool get isSupported =>
      globalContext.has('VideoEncoder') && globalContext.has('VideoFrame');

  /// Whether this browser can encode H.264 at [width] x [height] (rounded
  /// up to even) and [fps].
  static Future<bool> canEncode({
    required int width,
    required int height,
    int fps = 30,
    WebMp4Acceleration acceleration = WebMp4Acceleration.noPreference,
  }) async {
    if (!isSupported || width <= 0 || height <= 0 || fps <= 0) return false;
    final w = evenUp(width);
    final h = evenUp(height);
    return await _pickCodec(
          w,
          h,
          fps,
          defaultBitRate(w, h, fps),
          acceleration,
        ) !=
        null;
  }

  /// The bit rate used when none is given: 0.15 bits per pixel per frame,
  /// from 250 kbit/s to 20 Mbit/s.
  static int defaultBitRateFor(int width, int height, int fps) =>
      defaultBitRate(width, height, fps);

  /// The bit rate in bits per second, or `null` for [defaultBitRateFor].
  final int? bitRate;

  /// The longest stretch between key frames.
  final Duration keyFrameInterval;

  /// Whether to prefer the hardware or the software encoder.
  final WebMp4Acceleration acceleration;

  /// Called with the number of frames encoded so far and the total.
  final void Function(int encoded, int total)? onFrameEncoded;

  @override
  String get mimeType => 'video/mp4';

  /// The `avc1` codec string chosen by [start], such as `avc1.64001f`.
  String? get codecUsed => _codec;

  /// The width of the video, after rounding up to even.
  int? get encodedWidth => _started ? _width : null;

  /// The height of the video, after rounding up to even.
  int? get encodedHeight => _started ? _height : null;

  String? _codec;
  bool _started = false;
  bool _closed = false;
  var _width = 0;
  var _height = 0;
  var _sourceWidth = 0;
  var _sourceHeight = 0;
  var _fps = 0;
  var _total = 0;
  var _submitted = 0;
  var _encoded = 0;
  var _keyEvery = 1;
  Uint8List? _padded;
  web.VideoEncoder? _encoder;
  Uint8List? _avcC;
  Mp4Colour? _colour;
  final _samples = <Mp4Sample>[];
  WebMp4Exception? _error;

  /// Encoded frames the browser may queue before [addFrame] waits.
  static const _maxQueue = 8;

  @override
  Future<void> start({
    required int width,
    required int height,
    required int fps,
    required int totalFrames,
  }) async {
    if (_started) throw StateError('start() was already called.');
    if (!isSupported) {
      throw const WebMp4Exception(
        'This browser has no WebCodecs VideoEncoder.',
        code: 'unsupportedBrowser',
      );
    }
    if (width <= 0 || height <= 0 || fps <= 0) {
      throw ArgumentError('Invalid video ${width}x$height at $fps fps.');
    }
    _sourceWidth = width;
    _sourceHeight = height;
    _width = evenUp(width);
    _height = evenUp(height);
    _fps = fps;
    _total = totalFrames;
    _keyEvery = (keyFrameInterval.inMicroseconds * fps / 1e6).round();
    if (_keyEvery < 1) _keyEvery = 1;
    if (_width != width || _height != height) {
      _padded = Uint8List(_width * _height * 4);
    }

    final rate = bitRate ?? defaultBitRate(_width, _height, fps);
    final codec = await _pickCodec(_width, _height, fps, rate, acceleration);
    if (_closed) {
      throw const WebMp4Exception(
        'The export was cancelled.',
        code: 'cancelled',
      );
    }
    if (codec == null) {
      throw WebMp4Exception(
        'This browser has no H.264 encoder for ${_width}x$_height at '
        '$fps fps.',
        code: 'codecUnsupported',
      );
    }
    try {
      final encoder = web.VideoEncoder(
        web.VideoEncoderInit(output: _onChunk.toJS, error: _onError.toJS),
      );
      encoder.configure(
        _config(codec, _width, _height, fps, rate, acceleration),
      );
      _encoder = encoder;
    } catch (e) {
      throw WebMp4Exception(
        'Could not configure the encoder: $e',
        code: 'codecUnsupported',
        cause: e,
      );
    }
    _codec = codec;
    _started = true;
  }

  @override
  Future<void> addFrame(Uint8List rgbaBytes, Duration timestamp) async {
    final encoder = _ready();
    final expected = _sourceWidth * _sourceHeight * 4;
    if (rgbaBytes.length != expected) {
      throw ArgumentError.value(
        rgbaBytes.length,
        'rgbaBytes',
        'expected $expected bytes',
      );
    }
    // Let the browser drain its queue, so frames do not pile up in memory.
    while (encoder.encodeQueueSize > _maxQueue) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
      _ready();
    }
    final padded = _padded;
    final pixels = padded == null
        ? rgbaBytes
        : padRgba(
            rgbaBytes,
            _sourceWidth,
            _sourceHeight,
            _width,
            _height,
            padded,
          );
    web.VideoFrame? frame;
    try {
      // The constructor copies the pixels, so the caller may reuse them.
      frame = web.VideoFrame(
        pixels.toJS,
        web.VideoFrameBufferInit(
          format: 'RGBX',
          codedWidth: _width,
          codedHeight: _height,
          timestamp: timestamp.inMicroseconds,
          duration: (1e6 / _fps).round(),
        ),
      );
      encoder.encode(
        frame,
        web.VideoEncoderEncodeOptions(keyFrame: _submitted % _keyEvery == 0),
      );
      _submitted++;
    } catch (e) {
      throw _error ??
          WebMp4Exception(
            'Could not encode frame $_submitted: $e',
            code: 'encodeFailed',
            cause: e,
          );
    } finally {
      frame?.close();
    }
  }

  @override
  Future<Uint8List> finish() async {
    final encoder = _ready();
    try {
      await encoder.flush().toDart;
    } catch (e) {
      throw _error ??
          WebMp4Exception(
            'The encoder failed: $e',
            code: 'encodeFailed',
            cause: e,
          );
    }
    _ready();
    _close();
    final avcC = _avcC;
    if (avcC == null || _samples.isEmpty) {
      throw const WebMp4Exception(
        'The encoder produced no video.',
        code: 'encodeFailed',
      );
    }
    try {
      final muxer = Mp4Muxer(
        width: _width,
        height: _height,
        avcC: avcC,
        timescale: timescaleFor(_fps),
        defaultDuration: (1e6 / _fps).round(),
        colour: _colour,
      );
      _samples.forEach(muxer.add);
      return muxer.finish();
    } on Object catch (e) {
      throw WebMp4Exception(
        'Could not write the MP4: $e',
        code: 'encodeFailed',
        cause: e,
      );
    } finally {
      _samples.clear();
    }
  }

  @override
  Future<void> cancel() async {
    _close();
    _samples.clear();
  }

  web.VideoEncoder _ready() {
    final error = _error;
    if (error != null) throw error;
    final encoder = _encoder;
    if (_closed) {
      throw const WebMp4Exception(
        'The export was cancelled.',
        code: 'cancelled',
      );
    }
    if (!_started || encoder == null) {
      throw StateError('start() must complete first.');
    }
    return encoder;
  }

  void _close() {
    _closed = true;
    final encoder = _encoder;
    if (encoder != null && encoder.state != 'closed') {
      try {
        encoder.close();
      } catch (_) {
        // Already closed by an error.
      }
    }
  }

  void _onChunk(web.EncodedVideoChunk chunk, _ChunkMetadata? metadata) {
    if (_closed || _error != null) return;
    try {
      final config = metadata?.decoderConfig;
      final description = config?.description;
      if (description != null) {
        _avcC ??= _copyBytes(description);
        final space = config?.colorSpace;
        _colour ??= space == null
            ? null
            : Mp4Colour.fromWebCodecs(
                primaries: space.primaries,
                transfer: space.transfer,
                matrix: space.matrix,
                fullRange: space.fullRange,
              );
      }
      final data = JSUint8Array.withLength(chunk.byteLength);
      chunk.copyTo(data);
      _samples.add(
        Mp4Sample(
          data: data.toDart,
          timestamp: chunk.timestamp,
          duration: chunk.duration,
          isKeyFrame: chunk.type == 'key',
        ),
      );
      _encoded++;
      onFrameEncoded?.call(_encoded, _total);
    } catch (e) {
      _error ??= WebMp4Exception(
        'Could not read an encoded frame: $e',
        code: 'encodeFailed',
        cause: e,
      );
    }
  }

  void _onError(JSObject error) {
    _error ??= WebMp4Exception(
      'The encoder failed: ${(error as web.DOMException).message}',
      code: 'encodeFailed',
    );
  }

  static web.VideoEncoderConfig _config(
    String codec,
    int width,
    int height,
    int fps,
    int bitRate,
    WebMp4Acceleration acceleration,
  ) => web.VideoEncoderConfig(
    codec: codec,
    width: width,
    height: height,
    bitrate: bitRate,
    framerate: fps,
    hardwareAcceleration: acceleration.webName,
    latencyMode: 'quality',
    avc: web.AvcEncoderConfig(format: 'avc'),
  );

  static Future<String?> _pickCodec(
    int width,
    int height,
    int fps,
    int bitRate,
    WebMp4Acceleration acceleration,
  ) async {
    for (final codec in avcCodecCandidates(width, height, fps)) {
      try {
        final support = await web.VideoEncoder.isConfigSupported(
          _config(codec, width, height, fps, bitRate, acceleration),
        ).toDart;
        if (support.supported) return codec;
      } catch (_) {
        // A malformed or unknown codec string: try the next.
      }
    }
    return null;
  }

  /// Copies an `ArrayBuffer` or `ArrayBufferView` into Dart memory.
  static Uint8List _copyBytes(JSObject source) {
    final JSUint8Array view;
    if (source.isA<JSArrayBuffer>()) {
      view = JSUint8Array(source as JSArrayBuffer);
    } else {
      view = JSUint8Array(
        source.getProperty<JSArrayBuffer>('buffer'.toJS),
        source.getProperty<JSNumber>('byteOffset'.toJS).toDartInt,
        source.getProperty<JSNumber>('byteLength'.toJS).toDartInt,
      );
    }
    return Uint8List.fromList(view.toDart);
  }
}

/// `EncodedVideoChunkMetadata`, which `package:web` does not bind.
extension type _ChunkMetadata._(JSObject _) implements JSObject {
  external _DecoderConfig? get decoderConfig;
}

extension type _DecoderConfig._(JSObject _) implements JSObject {
  external JSObject? get description;
  external web.VideoColorSpaceInit? get colorSpace;
}
