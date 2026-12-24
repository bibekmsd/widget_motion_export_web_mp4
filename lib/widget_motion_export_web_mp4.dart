/// H.264 MP4 video for `widget_motion_export` in the browser, with
/// WebCodecs. Works with both the JS and the Wasm web compilers. No
/// server, no FFmpeg.
///
/// ```dart
/// final result = await const MotionExporter().exportVideo(
///   source,
///   encoder: WebMp4VideoEncoder(),
/// );
/// ```
///
/// Safe to import on every platform: outside the web,
/// [WebMp4VideoEncoder.isSupported] is `false` and starting an export
/// throws a [WebMp4Exception].
library;

export 'src/web_mp4_options.dart' show WebMp4Acceleration, WebMp4Exception;
export 'src/web_mp4_video_encoder.dart' show WebMp4VideoEncoder;
