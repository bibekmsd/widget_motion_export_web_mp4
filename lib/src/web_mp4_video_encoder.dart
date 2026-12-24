// The web implementation is the default so that the analyzer and dartdoc
// see it. `dart.library.io` (not `dart.library.js_interop`, which native
// platforms also report as available) picks the stub on native platforms.
export 'web_mp4_video_encoder_web.dart'
    if (dart.library.io) 'web_mp4_video_encoder_stub.dart';
